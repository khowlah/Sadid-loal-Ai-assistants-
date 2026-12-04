import 'package:llamadart/llamadart.dart';
import '../llm/model_catalog.dart';

/// Independent on-device neural embedding adapter (separate from chat LLMs).
abstract class NeuralEmbeddingAdapter {
  bool get isLoaded;
  String? get loadedModelId;
  Future<void> loadModel(EmbeddingModelSpec spec, String filePath, {required int threads});
  Future<List<double>> embed(String text, {bool normalize = true});
  Future<void> unload();
}

/// llama.cpp-backed neural embedding adapter via llamadart.
class LlamadartEmbeddingAdapter implements NeuralEmbeddingAdapter {
  LlamaEngine? _engine;
  String? _loadedModelId;

  @override
  bool get isLoaded => _engine != null && _loadedModelId != null;

  @override
  String? get loadedModelId => _loadedModelId;

  @override
  Future<void> loadModel(
    EmbeddingModelSpec spec,
    String filePath, {
    required int threads,
  }) async {
    if (_loadedModelId == spec.id && _engine != null) return;
    await unload();

    final engine = await LlamaEngine.load(
      LlamaModel(ModelSource.path(filePath)),
      params: LlamaCppModelParams(
        contextSize: spec.contextTokens,
        numberOfThreads: threads,
        numberOfThreadsBatch: threads,
      ),
    );
    if (!engine.supportsEmbeddings) {
      await engine.dispose();
      throw StateError('Loaded embedding runtime does not support embeddings.');
    }
    _engine = engine;
    _loadedModelId = spec.id;
  }

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    final engine = _engine;
    if (engine == null) {
      throw StateError('No neural embedding model is loaded.');
    }
    return await engine.embed(text, normalize: normalize);
  }

  @override
  Future<void> unload() async {
    final engine = _engine;
    _engine = null;
    _loadedModelId = null;
    if (engine != null) {
      await engine.dispose();
    }
  }
}
