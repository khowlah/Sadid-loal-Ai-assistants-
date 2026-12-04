import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rag_pdf_app/ai/embeddings/local_embedding_service.dart';
import 'package:rag_pdf_app/ai/llm/local_llm_service.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/llm/on_device_llm_runtime.dart';
import 'package:rag_pdf_app/ai/llm/response_guardrail.dart';
import 'package:rag_pdf_app/ai/rag/local_vector_store.dart';
import 'package:rag_pdf_app/ai/rag/rag_service.dart';
import 'package:rag_pdf_app/core/database/app_database.dart';
import 'package:rag_pdf_app/data/repositories/conversation_repository.dart';
import 'package:rag_pdf_app/data/repositories/document_repository.dart';
import 'package:rag_pdf_app/domain/contracts/contracts.dart';
import 'package:rag_pdf_app/domain/entities/conversation_entity.dart';
import 'package:rag_pdf_app/domain/entities/document_entity.dart';

class _QualityInspectingAdapter extends OnDeviceInferenceAdapter {
  bool _loaded = false;
  String? _modelId;
  final List<List<Map<String, String>>> sentPrompts = [];
  String nextReply = 'إجابة تجريبية مفيدة.';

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
  }

  @override
  Stream<String> generateChatStream({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async* {
    sentPrompts.add(messages);
    yield nextReply;
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async {
    sentPrompts.add(messages);
    return nextReply;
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

  group('ResponseGuardrail Verification', () {
    test('Strips fabricated page citations and keeps valid retrieved pages', () {
      const raw = 'الخلية هي وحدة البناء [صفحة 1] وتحتوي على النواة [صفحة 99].';
      final sanitized = ResponseGuardrail.sanitize(
        text: raw,
        allowedPageNumbers: {1, 2},
        responseMode: ResponseMode.documentGrounded,
      );
      expect(sanitized, contains('[صفحة 1]'));
      expect(sanitized, isNot(contains('99')));
    });

    test('Strips all page citations in general mode and collapses repetition', () {
      const raw = 'شرح عام [صفحة 4].\nنعم نعم نعم نعم نعم\nسطر مكرر\nسطر مكرر';
      final sanitized = ResponseGuardrail.sanitize(
        text: raw,
        allowedPageNumbers: const {},
        responseMode: ResponseMode.general,
      );
      expect(sanitized, isNot(contains('[صفحة 4]')));
      expect(sanitized, isNot(contains('نعم نعم نعم')));
      expect(RegExp('سطر مكرر').allMatches(sanitized).length, equals(1));
    });
  });

  group('Conversation Quality, OlderHits Memory & Mode-Specific Prompts', () {
    late Directory tempDir;
    late ModelManagerService modelManager;
    late _QualityInspectingAdapter adapter;
    late LocalLLMService llmService;
    late ConversationRepository convRepo;
    late DocumentRepository docRepo;
    late LocalVectorStore vectorStore;
    late LocalEmbeddingService embeddingService;
    late RAGService ragService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sadid_quality_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall methodCall) async => tempDir.path,
      );
      modelManager = ModelManagerService(dirProvider: () async => tempDir);
      await _createDummyGguf(modelManager, ModelCatalog.qwen05B);
      await _createDummyGguf(modelManager, ModelCatalog.qwen15B);

      adapter = _QualityInspectingAdapter();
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

      final db = await AppDatabase().database;
      await db.delete('conversations', where: 'id LIKE ?', whereArgs: ['qual-%']);
      await db.delete('documents', where: 'id LIKE ?', whereArgs: ['qual-%']);
    });

    tearDown(() async {
      final db = await AppDatabase().database;
      await db.delete('conversations', where: 'id LIKE ?', whereArgs: ['qual-%']);
      await db.delete('documents', where: 'id LIKE ?', whereArgs: ['qual-%']);
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('General mode uses general-only System Prompt with anti-hallucination rule', () async {
      final now = DateTime.now().toUtc();
      final conv = ConversationEntity(id: 'qual-gen', title: 'عام', createdAt: now, updatedAt: now);
      await convRepo.createConversation(conv);

      adapter.nextReply = 'الخلية هي الوحدة الأساسية في الكائنات الحية، وتقوم بعمليات الأيض والتكاثر.';
      final reply = await ragService.askQuestion(
        conversationId: conv.id,
        question: 'ما هي الخلية؟',
        modelId: ModelCatalog.qwen05B.id,
      );

      final sysMsg = adapter.sentPrompts.last.first['content'] ?? '';
      expect(sysMsg, contains('لا تختلق حقائق'));
      expect(sysMsg, isNot(contains('(documentGrounded)')));
      expect(reply.responseMode, equals('general'));
    });

    test('Older message outside last 6 turns actually reaches LLM in chronological order without duplication', () async {
      final now = DateTime.now().toUtc();
      final conv = ConversationEntity(id: 'qual-mem', title: 'ذاكرة', createdAt: now, updatedAt: now);
      await convRepo.createConversation(conv);

      // Insert 1 older key message + 7 recent unrelated turns (total 8 messages before new question)
      await convRepo.insertMessage(MessageEntity(
        id: 'qual-m0',
        conversationId: conv.id,
        role: 'user',
        content: 'خوارزمية ديكسترا تحسب أقصر مسار في الرسم البياني الموزون.',
        createdAt: now,
      ));
      for (int i = 1; i <= 7; i++) {
        await convRepo.insertMessage(MessageEntity(
          id: 'qual-m$i',
          conversationId: conv.id,
          role: i.isOdd ? 'assistant' : 'user',
          content: 'نقاش لاحق رقم $i حول موضوع قواعد البيانات والفهرسة.',
          createdAt: now.add(Duration(minutes: i)),
        ));
      }

      await ragService.askQuestion(
        conversationId: conv.id,
        question: 'كيف تعمل خوارزمية ديكسترا؟',
        modelId: ModelCatalog.qwen15B.id,
      );

      final sent = adapter.sentPrompts.last;
      final dijkstraIdx = sent.indexWhere((m) => (m['content'] ?? '').contains('ديكسترا') && m['role'] == 'user');
      final recentIdx = sent.indexWhere((m) => (m['content'] ?? '').contains('نقاش لاحق رقم 7'));
      expect(dijkstraIdx, greaterThan(0)); // Reached the model!
      expect(dijkstraIdx, lessThan(recentIdx)); // Chronologically before recent turns!
    });

    test('Document grounded, notFoundInDocument, stepByStep Arabic preservation, and model switch', () async {
      final now = DateTime.now().toUtc();
      final conv = ConversationEntity(id: 'qual-doc', title: 'مستند', createdAt: now, updatedAt: now);
      await convRepo.createConversation(conv);

      final doc = DocumentEntity(
        id: 'qual-d1',
        title: 'مذكرة الشبكات',
        originalFileName: 'net.pdf',
        localPath: '${tempDir.path}/net.pdf',
        fileSize: 512,
        checksum: 'net',
        pageCount: 3,
        processingStatus: ProcessingStatus.completed,
        extractedTextAvailable: true,
        createdAt: now,
        updatedAt: now,
      );
      await docRepo.insertDocument(doc);
      const chunkText = 'بروتوكول TCP يضمن وصول البيانات بالترتيب الصحيح، ويعمل في طبقة النقل.';
      await vectorStore.saveChunks([
        DocumentChunkEntity(
          id: 'qual-c1',
          documentId: doc.id,
          chunkIndex: 0,
          content: chunkText,
          pageStart: 2,
          pageEnd: 2,
          embedding: await embeddingService.embedText(chunkText),
          createdAt: now,
        ),
      ]);
      await convRepo.linkDocumentToConversation(conv.id, doc.id);

      // 1. Document-grounded with fabricated page 99 stripped & valid page 2 preserved, plus stepByStep with Arabic commas intact
      adapter.nextReply = 'بروتوكول TCP يضمن الترتيب، كما يعمل في طبقة النقل [صفحة 2]. ويذكر أيضاً تفاصيل أخرى [صفحة 99].';
      final docReply = await ragService.askQuestion(
        conversationId: conv.id,
        question: 'ما وظيفة بروتوكول TCP؟',
        modelId: ModelCatalog.qwen05B.id,
        style: ExplanationStyle.stepByStep,
      );
      expect(docReply.content, contains('[صفحة 2]'));
      expect(docReply.content, isNot(contains('99')));
      // Must NOT split on Arabic comma "،" into broken numbered steps
      expect(docReply.content, contains('1. بروتوكول TCP يضمن الترتيب، كما يعمل في طبقة النقل'));

      // 2. Explicit doc question not found in file -> notFoundInDocument mode
      adapter.nextReply = 'النص المرفق لا يذكر التشفير الكمومي، لكنه يعتمد على ميكانيكا الكم لتأمين الاتصالات.';
      final nfReply = await ragService.askQuestion(
        conversationId: conv.id,
        question: 'ماذا يقول الملف عن التشفير الكمومي؟',
        modelId: ModelCatalog.qwen15B.id,
      );
      expect(nfReply.responseMode, equals('notFoundInDocument'));
      expect(nfReply.modelId, equals(ModelCatalog.qwen15B.id));
      // Context from previous turn ("TCP") is still passed after model switch
      expect(adapter.sentPrompts.last.any((m) => (m['content'] ?? '').contains('TCP')), isTrue);
    });
  });
}
