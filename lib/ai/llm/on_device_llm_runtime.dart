import 'dart:async';
import 'package:llamadart/llamadart.dart';
import 'model_catalog.dart';

/// Clean, replaceable abstraction over the on-device inference engine (llama.cpp).
abstract class OnDeviceInferenceAdapter {
  bool get isLoaded;
  String? get loadedModelId;
  bool get wasCancelled => false;
  Future<void> loadModel(LocalModelSpec spec, String filePath, {required int threads});
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  });
  Stream<String> generateChatStream({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async* {
    yield await generateChat(
      messages: messages,
      maxTokens: maxTokens,
      temperature: temperature,
    );
  }
  Future<void> cancelGeneration() async {}
  Future<void> unload();
}

/// Production on-device adapter backed by llamadart (llama.cpp FFI + worker isolate).
class LlamadartInferenceAdapter implements OnDeviceInferenceAdapter {
  LlamaEngine? _engine;
  String? _loadedModelId;
  bool _isBusy = false;
  bool _cancelRequested = false;

  @override
  bool get isLoaded => _engine != null && _loadedModelId != null;

  @override
  String? get loadedModelId => _loadedModelId;

  @override
  bool get wasCancelled => _cancelRequested;

  @override
  Future<void> loadModel(
    LocalModelSpec spec,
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
    _engine = engine;
    _loadedModelId = spec.id;
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async {
    final buffer = StringBuffer();
    await for (final piece in generateChatStream(
      messages: messages,
      maxTokens: maxTokens,
      temperature: temperature,
    )) {
      buffer.write(piece);
    }
    return buffer.toString().trim();
  }

  @override
  Stream<String> generateChatStream({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async* {
    final engine = _engine;
    if (engine == null) {
      throw StateError('No on-device model is currently loaded.');
    }
    if (_isBusy) {
      throw StateError('Inference engine is currently busy.');
    }

    _isBusy = true;
    _cancelRequested = false;
    try {
      final chatMessages = messages.map((m) {
        final roleStr = m['role'] ?? 'user';
        final role = switch (roleStr) {
          'system' => LlamaChatRole.system,
          'assistant' => LlamaChatRole.assistant,
          _ => LlamaChatRole.user,
        };
        return LlamaChatMessage.fromText(
          role: role,
          text: m['content'] ?? '',
        );
      }).toList();

      final stream = engine.create(
        chatMessages,
        params: GenerationParams(
          maxTokens: maxTokens,
          temp: temperature,
          topP: 0.9,
          penalty: 1.15,
        ),
      );

      await for (final chunk in stream) {
        if (_cancelRequested) break;
        final piece = chunk.choices.firstOrNull?.delta.content;
        if (piece != null && piece.isNotEmpty) {
          yield piece;
        }
      }
    } finally {
      _isBusy = false;
    }
  }

  @override
  Future<void> cancelGeneration() async {
    _cancelRequested = true;
    _engine?.cancelGeneration();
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
