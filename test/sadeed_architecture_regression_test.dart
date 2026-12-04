import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rag_pdf_app/ai/llm/local_llm_service.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/llm/offline_dialogue_engine.dart';
import 'package:rag_pdf_app/ai/llm/on_device_llm_runtime.dart';
import 'package:rag_pdf_app/ai/rag/conversation_context_manager.dart';
import 'package:rag_pdf_app/ai/rag/query_orchestrator.dart';
import 'package:rag_pdf_app/domain/contracts/contracts.dart';
import 'package:rag_pdf_app/domain/entities/conversation_entity.dart';
import 'package:rag_pdf_app/domain/entities/document_entity.dart';

class _MultiModelFakeAdapter extends OnDeviceInferenceAdapter {
  bool _loaded = false;
  String? _modelId;
  final List<String> loadHistory = [];
  int unloadCount = 0;

  @override
  bool get isLoaded => _loaded;

  @override
  String? get loadedModelId => _modelId;

  @override
  Future<void> loadModel(LocalModelSpec spec, String filePath, {required int threads}) async {
    if (_loaded && _modelId != spec.id) {
      await unload();
    }
    _loaded = true;
    _modelId = spec.id;
    loadHistory.add(spec.id);
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async {
    return 'إجابة من $_modelId';
  }

  @override
  Stream<String> generateChatStream({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async* {
    yield 'إجابة ';
    yield 'من $_modelId';
  }

  @override
  Future<void> cancelGeneration() async {}

  @override
  Future<void> unload() async {
    _loaded = false;
    _modelId = null;
    unloadCount++;
  }
}

Future<void> _createDummyGguf(ModelManagerService manager, LocalModelSpec spec) async {
  final file = File(await manager.getModelFilePath(spec));
  final raf = await file.open(mode: FileMode.write);
  await raf.writeString('GGUF');
  await raf.setPosition(52 * 1024 * 1024);
  await raf.writeByte(0);
  await raf.close();
}

void main() {
  group('Intent Classification Whole-Word Regression', () {
    test('Does not misclassify scientific terms containing substrings like مركز or صعوبات', () {
      expect(
        OfflineDialogueEngine.classifyIntent('ما هو مركز الثقل في الفيزياء؟'),
        equals(DialogIntent.documentQuery),
      );
      expect(
        OfflineDialogueEngine.classifyIntent('ما هي صعوبات التعلم وكيف نعالجها؟'),
        equals(DialogIntent.documentQuery),
      );
      expect(
        OfflineDialogueEngine.classifyIntent('ما هي روائع الأدب العربي في العصر العباسي؟'),
        equals(DialogIntent.documentQuery),
      );
    });
  });

  group('QueryOrchestrator Behavior', () {
    test('Skips retrieval for general questions when no documents are in scope', () async {
      final plan = await QueryOrchestrator.plan(
        question: 'ما هي الخلية؟',
        snapshot: const ConversationContextSnapshot(recentHistory: []),
        hasScopedDocs: false,
        style: ExplanationStyle.simple,
      );
      expect(plan.shouldRetrieve, isFalse);
      expect(plan.isConversational, isFalse);
    });

    test('Enables retrieval when scoped documents exist for topic queries', () async {
      final plan = await QueryOrchestrator.plan(
        question: 'ما هي مكونات الخلية في الكتاب؟',
        snapshot: const ConversationContextSnapshot(recentHistory: []),
        hasScopedDocs: true,
        style: ExplanationStyle.simple,
      );
      expect(plan.shouldRetrieve, isTrue);
      expect(plan.explicitDocRequest, isTrue);
    });
  });

  group('Token Budget & Long History Retrieval', () {
    test('fitTextToTokenBudget truncates cleanly within budget', () {
      final longText = List.generate(40, (i) => 'الخلية هي وحدة البناء الأساسية رقم $i في الكائنات الحية.').join('\n');
      final fitted = ConversationContextManager.fitTextToTokenBudget(longText, 120);
      expect(ConversationContextManager.estimateTokens(fitted), lessThanOrEqualTo(130));
      expect(fitted.length, lessThan(longText.length));
    });

    test('retrieveRelevantOlderMessages recalls earlier turns outside 6-message window', () {
      final now = DateTime.now().toUtc();
      final messages = [
        MessageEntity(
          id: 'm0',
          conversationId: 'c1',
          role: 'user',
          content: 'أخبرني عن خوارزمية ديكسترا لإيجاد أقصر مسار',
          createdAt: now,
        ),
        MessageEntity(
          id: 'm1',
          conversationId: 'c1',
          role: 'assistant',
          content: 'خوارزمية ديكسترا تحسب أقصر مسار في الرسم البياني الموزون.',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
        for (int i = 2; i < 10; i++)
          MessageEntity(
            id: 'm$i',
            conversationId: 'c1',
            role: i.isEven ? 'user' : 'assistant',
            content: 'موضوع مختلف تماماً رقم $i عن قواعد البيانات',
            createdAt: now.add(Duration(minutes: i)),
          ),
      ];

      final hits = ConversationContextManager.retrieveRelevantOlderMessages(
        query: 'كيف تعمل ديكسترا؟',
        allMessages: messages,
      );
      expect(hits, isNotEmpty);
      expect(hits.first['content'], contains('ديكسترا'));
    });
  });

  group('Multi-Model Per-Message Switching & Streaming', () {
    test('Switches models safely per message and streams tokens', () async {
      final tempDir = await Directory.systemTemp.createTemp('sadid_multi_model_');
      try {
        final manager = ModelManagerService(dirProvider: () async => tempDir);
        await _createDummyGguf(manager, ModelCatalog.qwen05B);
        await _createDummyGguf(manager, ModelCatalog.gemma2_2B);

        final adapter = _MultiModelFakeAdapter();
        final llm = LocalLLMService(modelManager: manager, adapter: adapter);

        // Message 1 with Qwen 0.5B
        final deltas = <String>[];
        LLMGenerationResult? res1;
        await for (final ev in llm.generateStreamWithMetadata(
          prompt: 'ما هي الخلية؟',
          question: 'ما هي الخلية؟',
          contextText: '',
          responseMode: ResponseMode.general,
          modelId: ModelCatalog.qwen05B.id,
        )) {
          if (ev.delta != null) deltas.add(ev.delta!);
          if (ev.finalResult != null) res1 = ev.finalResult;
        }

        expect(deltas.join(), contains('qwen2_5_0_5b_q4'));
        expect(res1?.usedRealLlm, isTrue);
        expect(res1?.modelId, equals(ModelCatalog.qwen05B.id));
        expect(res1?.runtimeLabel, equals(ModelCatalog.qwen05B.shortLabel));

        // Message 2 with Gemma 2 2B in the same session
        final res2 = await llm.generateWithMetadata(
          prompt: 'لخصها',
          question: 'لخصها',
          contextText: '',
          responseMode: ResponseMode.general,
          modelId: ModelCatalog.gemma2_2B.id,
        );

        expect(res2.usedRealLlm, isTrue);
        expect(res2.modelId, equals(ModelCatalog.gemma2_2B.id));
        expect(adapter.loadHistory, equals([ModelCatalog.qwen05B.id, ModelCatalog.gemma2_2B.id]));
        expect(adapter.unloadCount, equals(1));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
