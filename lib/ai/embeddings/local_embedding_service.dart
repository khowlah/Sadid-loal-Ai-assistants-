import 'dart:convert';
import 'dart:math';
import '../../core/utils/arabic_linguistics.dart';
import '../../domain/contracts/contracts.dart';
import '../llm/model_catalog.dart';
import '../llm/model_manager_service.dart';
import 'neural_embedding_adapter.dart';

/// Hybrid-ready On-Device Embedding Service (384-d):
/// - Primary: Independent neural `multilingual-e5-small` (Q8_0 GGUF via llama.cpp) when installed,
///   with task-specific `'passage: '` and `'query: '` prefixes.
/// - Fallback: Offline morphology-aware 384-d feature hashing + Arabic stem & synonym projection,
///   ensuring zero-crash operation even before E5 is downloaded.
class LocalEmbeddingService implements EmbeddingServiceContract {
  static const int vectorDimension = 384;
  static const String hashModelId = 'local-hash-v1';

  final ModelManagerService _modelManager;
  final NeuralEmbeddingAdapter _neuralAdapter;
  bool _neuralDisabledDueToError = false;

  LocalEmbeddingService({
    ModelManagerService? modelManager,
    NeuralEmbeddingAdapter? neuralAdapter,
  })  : _modelManager = modelManager ?? ModelManagerService(),
        _neuralAdapter = neuralAdapter ?? LlamadartEmbeddingAdapter();

  String get activeModelId =>
      (_neuralAdapter.isLoaded && !_neuralDisabledDueToError)
          ? ModelCatalog.e5SmallQ8.id
          : hashModelId;

  bool get isNeuralLoaded => _neuralAdapter.isLoaded;

  @override
  Future<void> initialize() async {
    await ensureNeuralLoaded();
  }

  /// Lazily loads E5-small GGUF if downloaded; returns true if neural embeddings are active.
  Future<bool> ensureNeuralLoaded() async {
    if (_neuralDisabledDueToError) return false;
    if (_neuralAdapter.isLoaded) return true;

    try {
      final downloaded = await _modelManager.isEmbeddingModelDownloaded(ModelCatalog.e5SmallQ8);
      if (!downloaded) return false;
      final path = await _modelManager.getEmbeddingModelFilePath(ModelCatalog.e5SmallQ8);
      final caps = await ModelCatalog.detectCapabilities();
      await _neuralAdapter.loadModel(
        ModelCatalog.e5SmallQ8,
        path,
        threads: caps.recommendedThreads,
      );
      return true;
    } catch (_) {
      _neuralDisabledDueToError = true;
      return false;
    }
  }

  Future<void> releaseNeuralResources() async {
    await _neuralAdapter.unload();
  }

  void resetNeuralErrorFlag() {
    _neuralDisabledDueToError = false;
  }

  /// Embeds a document passage/chunk (prepends E5 `'passage: '` prefix when neural E5 is active).
  Future<List<double>> embedPassage(String text) => _embedWithPrefix(text, prefix: 'passage: ');

  /// Embeds a search query (prepends E5 `'query: '` prefix when neural E5 is active).
  Future<List<double>> embedQuery(String text) => _embedWithPrefix(text, prefix: 'query: ');

  @override
  Future<List<double>> embedText(String text) => embedPassage(text);

  Future<List<double>> _embedWithPrefix(String text, {required String prefix}) async {
    final clean = text.trim();
    if (clean.isEmpty) return List<double>.filled(vectorDimension, 0.0);

    if (await ensureNeuralLoaded()) {
      try {
        // Keep input within E5's 512-token context (~900 Arabic chars / ~1400 mixed chars)
        final truncated = clean.length > 1100 ? clean.substring(0, 1100) : clean;
        final vec = await _neuralAdapter.embed('$prefix$truncated', normalize: true);
        if (vec.length == vectorDimension) {
          return vec;
        }
      } catch (_) {
        // Safe fallback to hash embedding if a chunk overflows or native inference fails
      }
    }

    return _hashEmbed(clean);
  }

  List<double> _hashEmbed(String clean) {
    final vector = List<double>.filled(vectorDimension, 0.0);
    final normText = ArabicLinguistics.normalize(clean);
    final words = normText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return vector;

    for (int wIdx = 0; wIdx < words.length; wIdx++) {
      final word = words[wIdx];
      final stem = ArabicLinguistics.stemWord(word);
      final weight = 1.0 + (1.0 / sqrt(wIdx + 1));

      _projectToken(vector, word, weight: weight * 1.0);
      if (stem != word) {
        _projectToken(vector, stem, weight: weight * 0.85);
      }

      final chars = word.runes.toList();
      for (int n = 3; n <= 4; n++) {
        if (chars.length >= n) {
          for (int i = 0; i <= chars.length - n; i++) {
            final gram = String.fromCharCodes(chars.sublist(i, i + n));
            _projectToken(vector, gram, weight: weight * 0.4);
          }
        }
      }

      final expanded = ArabicLinguistics.expandQuery(word);
      for (final syn in expanded) {
        if (syn != word && syn != stem) {
          _projectToken(vector, syn, weight: weight * 0.55);
        }
      }
    }

    double norm = 0.0;
    for (int i = 0; i < vectorDimension; i++) {
      norm += vector[i] * vector[i];
    }
    norm = sqrt(norm);

    if (norm > 1e-9) {
      for (int i = 0; i < vectorDimension; i++) {
        vector[i] /= norm;
      }
    }

    return vector;
  }

  @override
  Future<List<List<double>>> embedBatch(List<String> texts) async {
    final List<List<double>> results = [];
    for (final text in texts) {
      results.add(await embedText(text));
    }
    return results;
  }

  void _projectToken(List<double> vector, String token, {required double weight}) {
    final h1 = _fnv1aHash(token);
    final h2 = _djb2Hash(token);

    final idx1 = (h1.abs()) % vectorDimension;
    final sign1 = (h1 % 2 == 0) ? 1.0 : -1.0;
    vector[idx1] += sign1 * weight;

    final idx2 = (h2.abs()) % vectorDimension;
    final sign2 = (h2 % 2 == 0) ? 1.0 : -1.0;
    vector[idx2] += sign2 * (weight * 0.7);

    final idx3 = ((idx1 + idx2) ~/ 2) % vectorDimension;
    vector[idx3] += sin(h1.toDouble()) * (weight * 0.35);
  }

  int _fnv1aHash(String str) {
    var hash = 0x811c9dc5;
    final bytes = utf8.encode(str);
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  int _djb2Hash(String str) {
    var hash = 5381;
    final bytes = utf8.encode(str);
    for (final b in bytes) {
      hash = (((hash << 5) + hash) + b) & 0x7FFFFFFF;
    }
    return hash;
  }
}
