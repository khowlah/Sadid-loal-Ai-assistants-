import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rag_pdf_app/ai/embeddings/local_embedding_service.dart';
import 'package:rag_pdf_app/ai/llm/local_llm_service.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/llm/offline_dialogue_engine.dart';
import 'package:rag_pdf_app/ai/llm/on_device_llm_runtime.dart';
import 'package:rag_pdf_app/ai/rag/conversation_context_manager.dart';
import 'package:rag_pdf_app/domain/contracts/contracts.dart';
import 'package:rag_pdf_app/domain/entities/conversation_entity.dart';
import 'package:rag_pdf_app/domain/entities/document_entity.dart';

class _FakeOnDeviceAdapter extends OnDeviceInferenceAdapter {
  bool _loaded = false;
  String? _modelId;
  int loadCount = 0;
  int unloadCount = 0;
  List<Map<String, String>>? lastMessages;

  @override
  bool get isLoaded => _loaded;

  @override
  String? get loadedModelId => _modelId;

  @override
  Future<void> loadModel(LocalModelSpec spec, String filePath, {required int threads}) async {
    _loaded = true;
    _modelId = spec.id;
    loadCount++;
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async {
    lastMessages = messages;
    return 'أهلاً بك! أنا بخير وجاهز للمذاكرة.';
  }

  @override
  Future<void> unload() async {
    _loaded = false;
    _modelId = null;
    unloadCount++;
  }
}

void main() {
  final embeddingService = LocalEmbeddingService();

  group('Semantic & Structural Intent Routing', () {
    test('Detects explicit document requests vs general queries', () {
      expect(
        OfflineDialogueEngine.isExplicitDocumentRequest('ماذا يقول الملف عن التطبيع؟'),
        isTrue,
      );
      expect(
        OfflineDialogueEngine.isExplicitDocumentRequest('اشرح الفصل الأول صفحة 12'),
        isTrue,
      );
      expect(
        OfflineDialogueEngine.isExplicitDocumentRequest('Explain database normalization'),
        isFalse,
      );
      expect(
        OfflineDialogueEngine.isExplicitDocumentRequest('كيف أنظم وقت نومي؟'),
        isFalse,
      );
    });

    test('Detects hybrid requests for real-life examples and beginner explanations', () {
      expect(
        OfflineDialogueEngine.isHybridRequest('اشرح المعلومة بمثال من الحياة', ExplanationStyle.simple),
        isTrue,
      );
      expect(
        OfflineDialogueEngine.isHybridRequest('ما هي الفهرسة؟', ExplanationStyle.realLifeExample),
        isTrue,
      );
      expect(
        OfflineDialogueEngine.isHybridRequest('ما تعريف الفهرسة؟', ExplanationStyle.simple),
        isFalse,
      );
    });

    test('Understands paraphrased summarize & follow-up requests semantically', () async {
      final sumIntent = await OfflineDialogueEngine.classifyIntentSemantic(
        'Give me the bottom line',
        hasHistory: true,
        embeddingService: embeddingService,
      );
      expect(sumIntent, equals(DialogIntent.summarize));

      final followUpIntent = await OfflineDialogueEngine.classifyIntentSemantic(
        'اشرح النوع الثاني بمثال',
        hasHistory: true,
        embeddingService: embeddingService,
      );
      expect(followUpIntent, equals(DialogIntent.followUp));
    });
  });

  group('ConversationContextManager 3-Tier Memory & Isolation', () {
    test('Builds rolling summary when conversation exceeds 6 messages', () {
      final now = DateTime.now().toUtc();
      final conv = ConversationEntity(
        id: 'conv-1',
        title: 'Database Study',
        createdAt: now,
        updatedAt: now,
      );

      final messages = List.generate(10, (i) {
        final isUser = i % 2 == 0;
        return MessageEntity(
          id: 'm-$i',
          conversationId: 'conv-1',
          role: isUser ? 'user' : 'assistant',
          content: isUser ? 'سؤال رقم $i عن قواعد البيانات' : 'إجابة رقم $i حول الفهرسة والتطبيع',
          createdAt: now.add(Duration(minutes: i)),
        );
      });

      final snapshot = ConversationContextManager.buildSnapshot(
        conversation: conv,
        messages: messages,
        isTopicMessage: (_) => true,
      );

      expect(snapshot.recentHistory.length, equals(6));
      expect(snapshot.rollingSummary, isNotNull);
      expect(snapshot.rollingSummary!.isNotEmpty, isTrue);
      expect(snapshot.rollingSummary, contains('سؤال رقم 0'));
    });

    test('Extracts numbered entities and resolves ordinal follow-ups', () {
      final now = DateTime.now().toUtc();

      const assistantReply = '''أنواع التطبيع هي:
1. النموذج الطبيعي الأول (1NF): يمنع تكرار القيم في الخلية.
2. النموذج الطبيعي الثاني (2NF): يزيل الاعتماد الجزئي على المفتاح.
3. النموذج الطبيعي الثالث (3NF): يزيل الاعتماد المتعدي.''';

      final updated = ConversationContextManager.computeUpdatedState(
        previous: const ConversationContextSnapshot(recentHistory: []),
        allMessagesAfterTurn: [
          MessageEntity(
            id: 'u1',
            conversationId: 'conv-2',
            role: 'user',
            content: 'ما أنواع التطبيع؟',
            createdAt: now,
          ),
          MessageEntity(
            id: 'a1',
            conversationId: 'conv-2',
            role: 'assistant',
            content: assistantReply,
            createdAt: now,
          ),
        ],
        userQuestion: 'ما أنواع التطبيع؟',
        assistantAnswer: assistantReply,
        responseMode: 'documentGrounded',
        isTopicTurn: true,
      );

      final snapshotWithEntities = ConversationContextSnapshot(
        recentHistory: const [],
        activeTopic: updated['activeTopic'],
        keyEntities: updated['keyEntities'],
        lastMode: updated['lastMode'] ?? 'general',
      );

      final hint = ConversationContextManager.resolveFollowUpHint(
        'اشرح النوع الثاني بمثال',
        snapshotWithEntities,
      );
      expect(hint, isNotNull);
      expect(hint, contains('النموذج الطبيعي الثاني'));
    });

    test('Keeps separate conversations strictly isolated', () {
      final now = DateTime.now().toUtc();
      final convA = ConversationEntity(
        id: 'conv-A',
        title: 'Biology',
        createdAt: now,
        updatedAt: now,
        activeTopic: 'الخلية الحية',
        keyEntities: 'النواة | السيتوبلازم',
        lastMode: 'documentGrounded',
      );
      final convB = ConversationEntity(
        id: 'conv-B',
        title: 'New Chat',
        createdAt: now,
        updatedAt: now,
      );

      final snapB = ConversationContextManager.buildSnapshot(
        conversation: convB,
        messages: const [],
        isTopicMessage: (_) => false,
      );

      expect(snapB.hasHistory, isFalse);
      expect(snapB.activeTopic, isNull);
      expect(snapB.keyEntities, isNull);
      expect(snapB.lastMode, equals('general'));
      expect(convA.activeTopic, isNot(equals(snapB.activeTopic)));
    });
  });

  group('LocalLLMService Runtime Transparency & Adaptive Selection', () {
    test('Selects Qwen 0.5B on 4GB devices and Qwen 1.5B on 6GB+ devices', () {
      const lowRam = DeviceCapabilityProfile(
        totalRamMb: 4096,
        cpuCores: 4,
        recommendedThreads: 3,
        platformName: 'android',
      );
      const highRam = DeviceCapabilityProfile(
        totalRamMb: 8192,
        cpuCores: 8,
        recommendedThreads: 4,
        platformName: 'android',
      );

      expect(ModelCatalog.selectAdaptiveModel(lowRam).id, equals(ModelCatalog.qwen05B.id));
      expect(ModelCatalog.selectAdaptiveModel(highRam).id, equals(ModelCatalog.qwen15B.id));
    });

    test('Marks fallback explicitly when no GGUF model is downloaded', () async {
      final tempDir = await Directory.systemTemp.createTemp('sadid_empty_models_');
      try {
        final manager = ModelManagerService(dirProvider: () async => tempDir);
        final llm = LocalLLMService(
          modelManager: manager,
          adapter: _FakeOnDeviceAdapter(),
        );
        final result = await llm.generateWithMetadata(
          prompt: 'كيفك',
          question: 'كيفك',
          contextText: '',
          responseMode: ResponseMode.general,
        );

        expect(result.usedRealLlm, isFalse);
        expect(result.text, isNot(contains('لقيت هذا النص في المستند')));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('Loads single on-device model lazily, generates response, and releases resources', () async {
      final tempDir = await Directory.systemTemp.createTemp('sadid_fake_models_');
      try {
        final manager = ModelManagerService(dirProvider: () async => tempDir);
        final modelFile = File(await manager.getModelFilePath(ModelCatalog.qwen05B));
        // Create dummy >50MB GGUF-like placeholder? Instead test 51MB sparse or check setActiveModel + file
        final raf = await modelFile.open(mode: FileMode.write);
        await raf.writeString('GGUF');
        await raf.setPosition(52 * 1024 * 1024);
        await raf.writeByte(0);
        await raf.close();
        await manager.setActiveModel(ModelCatalog.qwen05B.id);

        final fakeAdapter = _FakeOnDeviceAdapter();
        final llm = LocalLLMService(modelManager: manager, adapter: fakeAdapter);

        final result = await llm.generateWithMetadata(
          prompt: 'كيفك؟',
          question: 'كيفك؟',
          contextText: '',
          responseMode: ResponseMode.general,
          documentDigest: 'المستند «الأحياء» (10 صفحة)',
        );

        expect(result.usedRealLlm, isTrue);
        expect(fakeAdapter.loadCount, equals(1));
        expect(fakeAdapter.lastMessages?.first['content'], contains('الأحياء'));

        await llm.releaseResources();
        expect(fakeAdapter.isLoaded, isFalse);
        expect(fakeAdapter.unloadCount, equals(1));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
