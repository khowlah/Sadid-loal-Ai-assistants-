import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rag_pdf_app/ai/embeddings/local_embedding_service.dart';
import 'package:rag_pdf_app/ai/llm/local_llm_service.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/llm/on_device_llm_runtime.dart';
import 'package:rag_pdf_app/ai/rag/local_vector_store.dart';
import 'package:rag_pdf_app/ai/rag/rag_service.dart';
import 'package:rag_pdf_app/core/database/app_database.dart';
import 'package:rag_pdf_app/data/repositories/conversation_repository.dart';
import 'package:rag_pdf_app/data/repositories/document_repository.dart';
import 'package:rag_pdf_app/domain/entities/conversation_entity.dart';
import 'package:rag_pdf_app/domain/entities/document_entity.dart';

class _RecordingAdapter extends OnDeviceInferenceAdapter {
  bool _loaded = false;
  String? _modelId;
  bool _cancelled = false;
  final List<String> loadedModels = [];
  final List<List<Map<String, String>>> recordedPrompts = [];

  @override
  bool get isLoaded => _loaded;

  @override
  String? get loadedModelId => _modelId;

  @override
  bool get wasCancelled => _cancelled;

  @override
  Future<void> loadModel(LocalModelSpec spec, String filePath, {required int threads}) async {
    if (_loaded && _modelId != spec.id) {
      await unload();
    }
    _loaded = true;
    _modelId = spec.id;
    loadedModels.add(spec.id);
  }

  @override
  Stream<String> generateChatStream({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async* {
    _cancelled = false;
    recordedPrompts.add(messages);
    final lastUser = messages.last['content'] ?? '';
    if (lastUser.contains('السياق المرجعي')) {
      yield 'استناداً إلى المستند [صفحة 1]: الإجابة المستخلصة من النص بنجاح.';
    } else {
      yield 'إجابة من المعرفة العامة للنموذج ($_modelId): الخلية هي وحدة البناء الأساسية.';
    }
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async {
    final buf = StringBuffer();
    await for (final d in generateChatStream(
      messages: messages,
      maxTokens: maxTokens,
      temperature: temperature,
    )) {
      buf.write(d);
    }
    return buf.toString();
  }

  @override
  Future<void> cancelGeneration() async {
    _cancelled = true;
  }

  @override
  Future<void> unload() async {
    _loaded = false;
    _modelId = null;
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
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Sadeed End-to-End SQLite + RAG + Memory + Multi-Model Integration', () {
    late Directory tempDir;
    late ModelManagerService modelManager;
    late _RecordingAdapter adapter;
    late LocalLLMService llmService;
    late ConversationRepository convRepo;
    late DocumentRepository docRepo;
    late LocalVectorStore vectorStore;
    late LocalEmbeddingService embeddingService;
    late RAGService ragService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sadid_e2e_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall methodCall) async => tempDir.path,
      );
      modelManager = ModelManagerService(dirProvider: () async => tempDir);
      await _createDummyGguf(modelManager, ModelCatalog.qwen05B);
      await _createDummyGguf(modelManager, ModelCatalog.gemma2_2B);

      adapter = _RecordingAdapter();
      llmService = LocalLLMService(modelManager: modelManager, adapter: adapter);
      convRepo = ConversationRepository();
      docRepo = DocumentRepository();
      vectorStore = LocalVectorStore();
      embeddingService = LocalEmbeddingService();
      ragService = RAGService(
        convRepo: convRepo,
        docRepo: docRepo,
        vectorStore: vectorStore,
        embeddingService: embeddingService,
        llmService: llmService,
      );

      // Clean test records if reusing shared sadid_app_v1.db
      final db = await AppDatabase().database;
      await db.delete('conversations', where: 'id LIKE ?', whereArgs: ['e2e-%']);
      await db.delete('documents', where: 'id LIKE ?', whereArgs: ['e2e-%']);
    });

    tearDown(() async {
      final db = await AppDatabase().database;
      await db.delete('conversations', where: 'id LIKE ?', whereArgs: ['e2e-%']);
      await db.delete('documents', where: 'id LIKE ?', whereArgs: ['e2e-%']);
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {
          // AppDatabase singleton may hold the SQLite file lock on Windows until process exit.
        }
      }
    });

    test('General question without docs, doc isolation, synonym/multi-page retrieval, and model switching', () async {
      final now = DateTime.now().toUtc();

      // 1. Create Conversation A (general question without any document)
      final convA = ConversationEntity(
        id: 'e2e-conv-a',
        title: 'محادثة أ',
        createdAt: now,
        updatedAt: now,
      );
      await convRepo.createConversation(convA);

      final genReply = await ragService.askQuestion(
        conversationId: convA.id,
        question: 'ما هي الخلية؟',
        modelId: ModelCatalog.qwen05B.id,
      );
      expect(genReply.status, equals('completed_llm'));
      expect(genReply.modelId, equals(ModelCatalog.qwen05B.id));
      expect(genReply.responseMode, equals('general'));
      expect(genReply.sources, isEmpty);

      // 2. Index a Biology document and link ONLY to Conversation A
      final bioDoc = DocumentEntity(
        id: 'e2e-doc-bio',
        title: 'كتاب الأحياء',
        originalFileName: 'bio.pdf',
        localPath: '${tempDir.path}/bio.pdf',
        fileSize: 1024,
        checksum: 'abc',
        pageCount: 2,
        processingStatus: ProcessingStatus.completed,
        extractedTextAvailable: true,
        createdAt: now,
        updatedAt: now,
      );
      await docRepo.insertDocument(bioDoc);

      const chunk1Text = 'البطيخ فاكهة صيفية غنية بالماء وتساعد على ترطيب الجسم.';
      const chunk2Text = 'البناء الضوئي عملية تحول فيها النباتات الطاقة الضوئية إلى طاقة كيميائية في البلاستيدات الخضراء.';
      await vectorStore.saveChunks([
        DocumentChunkEntity(
          id: 'e2e-chk-1',
          documentId: bioDoc.id,
          chunkIndex: 0,
          content: chunk1Text,
          pageStart: 1,
          pageEnd: 1,
          embedding: await embeddingService.embedText(chunk1Text),
          createdAt: now,
        ),
        DocumentChunkEntity(
          id: 'e2e-chk-2',
          documentId: bioDoc.id,
          chunkIndex: 1,
          content: chunk2Text,
          pageStart: 2,
          pageEnd: 2,
          embedding: await embeddingService.embedText(chunk2Text),
          createdAt: now,
        ),
      ]);
      await convRepo.linkDocumentToConversation(convA.id, bioDoc.id);

      // 3. Ask in Conversation A using dialect/synonym ("الحبحب" instead of "البطيخ") + switch to Gemma 2B
      final docReply = await ragService.askQuestion(
        conversationId: convA.id,
        question: 'ما فوائد الحبحب؟',
        modelId: ModelCatalog.gemma2_2B.id,
      );
      expect(docReply.modelId, equals(ModelCatalog.gemma2_2B.id));
      expect(docReply.sources, isNotEmpty);
      expect(docReply.sources.first.pageNumber, equals(1));
      // Gemma 2B prompt must fold system prompt into user message (supportsSystemRole == false)
      expect(adapter.recordedPrompts.last.any((m) => m['role'] == 'system'), isFalse);
      // And must preserve prior conversation turn ("ما هي الخلية؟") across model switch
      expect(adapter.recordedPrompts.last.any((m) => (m['content'] ?? '').contains('ما هي الخلية؟')), isTrue);

      // 4. Ask something unrelated to the document in Conversation A -> must NOT fail or restrict
      final unrelatedReply = await ragService.askQuestion(
        conversationId: convA.id,
        question: 'اشرح مبدأ البرمجة كائنية التوجه في بايثون',
        modelId: ModelCatalog.qwen05B.id,
      );
      expect(unrelatedReply.responseMode, equals('general'));
      expect(unrelatedReply.status, equals('completed_llm'));

      // 5. Create Conversation B WITHOUT linking bioDoc -> must stay strictly isolated from bioDoc
      final convB = ConversationEntity(
        id: 'e2e-conv-b',
        title: 'محادثة ب',
        createdAt: now,
        updatedAt: now,
      );
      await convRepo.createConversation(convB);

      final isolatedReply = await ragService.askQuestion(
        conversationId: convB.id,
        question: 'ما فوائد الحبحب؟',
        modelId: ModelCatalog.qwen05B.id,
      );
      expect(isolatedReply.sources, isEmpty);
      expect(isolatedReply.responseMode, equals('general'));

      // 6. Verify persisted messages in SQLite retain model_id & history across reload
      final persistedA = await convRepo.getMessagesForConversation(convA.id);
      expect(persistedA.length, equals(6));
      expect(persistedA[1].modelId, equals(ModelCatalog.qwen05B.id));
      expect(persistedA[3].modelId, equals(ModelCatalog.gemma2_2B.id));
    });
  });
}
