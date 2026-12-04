import 'package:uuid/uuid.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../data/repositories/conversation_repository.dart';
import '../../data/repositories/document_repository.dart';
import '../../domain/contracts/contracts.dart';
import '../../domain/entities/conversation_entity.dart';
import '../../domain/entities/document_entity.dart';
import '../embeddings/local_embedding_service.dart';
import '../llm/local_llm_service.dart';
import '../llm/offline_dialogue_engine.dart';
import 'conversation_context_manager.dart';
import 'local_vector_store.dart';
import 'query_orchestrator.dart';

class RagStreamEvent {
  final String? partialText;
  final MessageEntity? completedMessage;

  const RagStreamEvent({this.partialText, this.completedMessage});
}

class RAGService implements RAGServiceContract {
  final ConversationRepository _convRepo;
  final DocumentRepository _docRepo;
  final LocalVectorStore _vectorStore;
  final LocalEmbeddingService _embeddingService;
  final LocalLLMService _llmService;
  final Uuid _uuid = const Uuid();

  RAGService({
    ConversationRepository? convRepo,
    DocumentRepository? docRepo,
    LocalVectorStore? vectorStore,
    LocalEmbeddingService? embeddingService,
    LocalLLMService? llmService,
  })  : _convRepo = convRepo ?? ConversationRepository(),
        _docRepo = docRepo ?? DocumentRepository(),
        _vectorStore = vectorStore ?? LocalVectorStore(),
        _embeddingService = embeddingService ?? LocalEmbeddingService(),
        _llmService = llmService ?? LocalLLMService();

  bool _isTopicIntent(DialogIntent intent) {
    return intent == DialogIntent.documentQuery ||
        intent == DialogIntent.comparison ||
        intent == DialogIntent.reasoning ||
        intent == DialogIntent.quiz ||
        intent == DialogIntent.summarize;
  }

  @override
  Future<List<MessageSourceEntity>> retrieveSources(String question, {List<String>? documentIds}) async {
    final queryEmbedding = await _embeddingService.embedQuery(question);
    final results = await _vectorStore.searchSimilar(
      queryEmbedding,
      queryText: question,
      queryEmbeddingModelId: _embeddingService.activeModelId,
      topK: 4,
      threshold: 0.15,
      documentIds: documentIds,
    );

    return results.map((r) => MessageSourceEntity(
      id: _uuid.v4(),
      messageId: '',
      chunkId: r['chunk_id'] as String,
      documentId: r['document_id'] as String,
      documentTitle: r['document_title'] as String? ?? '',
      pageNumber: r['page_start'] as int,
      relevanceScore: (r['score'] as double),
      quotedText: r['content'] as String,
    )).toList();
  }

  Future<void> cancelGeneration() => _llmService.cancelGeneration();

  @override
  Future<MessageEntity> askQuestion({
    required String conversationId,
    required String question,
    List<String>? documentIds,
    bool includeAllLibraryDocs = false,
    String? modelId,
    ExplanationStyle style = ExplanationStyle.simple,
  }) async {
    MessageEntity? finalMsg;
    await for (final event in askQuestionStream(
      conversationId: conversationId,
      question: question,
      documentIds: documentIds,
      includeAllLibraryDocs: includeAllLibraryDocs,
      modelId: modelId,
      style: style,
    )) {
      if (event.completedMessage != null) {
        finalMsg = event.completedMessage;
      }
    }
    return finalMsg!;
  }

  /// Streams partial generation tokens and yields the final persisted [MessageEntity].
  Stream<RagStreamEvent> askQuestionStream({
    required String conversationId,
    required String question,
    List<String>? documentIds,
    bool includeAllLibraryDocs = false,
    String? modelId,
    ExplanationStyle style = ExplanationStyle.simple,
  }) async* {
    // 1. Load isolated conversation state & build 3-tier context snapshot
    final conversation = await _convRepo.getConversationById(conversationId);
    final previousMessages = await _convRepo.getMessagesForConversation(conversationId);
    final snapshot = ConversationContextManager.buildSnapshot(
      conversation: conversation,
      messages: previousMessages,
      isTopicMessage: (content) =>
          _isTopicIntent(OfflineDialogueEngine.classifyIntent(content)),
    );

    // Save user message with selected model metadata
    final userMsg = MessageEntity(
      id: _uuid.v4(),
      conversationId: conversationId,
      role: 'user',
      content: question,
      modelId: modelId,
      createdAt: DateTime.now().toUtc(),
    );
    await _convRepo.insertMessage(userMsg);

    // 2. Strict document scoping: never leak documents from other conversations
    // unless the user explicitly requested "all library documents".
    final List<String>? effectiveDocIds;
    if (documentIds != null && documentIds.isNotEmpty) {
      effectiveDocIds = documentIds;
    } else if (conversation != null && conversation.documentIds.isNotEmpty) {
      effectiveDocIds = conversation.documentIds;
    } else {
      effectiveDocIds = null;
    }

    final allDocs = await _docRepo.getAllDocuments();
    final completedDocs = allDocs
        .where((d) => d.processingStatus == ProcessingStatus.completed)
        .toList();

    final List<DocumentEntity> activeDocs;
    final scopedIds = effectiveDocIds;
    if (scopedIds != null) {
      activeDocs = completedDocs.where((d) => scopedIds.contains(d.id)).toList();
    } else if (includeAllLibraryDocs) {
      activeDocs = completedDocs;
    } else {
      activeDocs = const [];
    }
    final hasScopedDocs = activeDocs.isNotEmpty;

    final documentDigest = activeDocs.isEmpty
        ? null
        : activeDocs
            .take(3)
            .map((d) => d.documentSummary?.isNotEmpty == true
                ? d.documentSummary!
                : 'المستند «${ArabicTextNormalizer.fix(d.title)}» (${d.pageCount} صفحة)')
            .join('\n');

    // 3. Intelligent Query Orchestration
    final plan = await QueryOrchestrator.plan(
      question: question,
      snapshot: snapshot,
      hasScopedDocs: hasScopedDocs,
      style: style,
      embeddingService: _embeddingService,
    );

    List<Map<String, dynamic>> results = const [];
    String? carryoverContext;
    ResponseMode responseMode;

    if (!plan.shouldRetrieve) {
      responseMode = ResponseMode.general;
    } else {
      final Map<String, Map<String, dynamic>> mergedHits = {};

      for (final sq in plan.subQueries) {
        final qVec = await _embeddingService.embedQuery(sq);
        final hits = await _vectorStore.searchSimilar(
          qVec,
          queryText: sq,
          queryEmbeddingModelId: _embeddingService.activeModelId,
          topK: plan.subQueries.length > 1 ? 2 : plan.topK,
          threshold: 0.16,
          documentIds: effectiveDocIds,
        );
        for (final h in hits) {
          final cid = h['chunk_id'] as String;
          final existing = mergedHits[cid];
          if (existing == null || (h['score'] as double) > (existing['score'] as double)) {
            mergedHits[cid] = h;
          }
        }
      }

      final sortedHits = mergedHits.values.toList()
        ..sort((a, b) => (b['score'] as double).compareTo(a['score'] as double));
      results = await _vectorStore.expandWithNeighbors(
        sortedHits.take(plan.topK).toList(),
        radius: 1,
      );

      if (results.isEmpty) {
        if (plan.isFollowUp &&
            snapshot.lastMode != 'general' &&
            snapshot.lastSourceContext != null &&
            snapshot.lastSourceContext!.isNotEmpty) {
          carryoverContext = snapshot.lastSourceContext;
          responseMode = plan.isHybrid
              ? ResponseMode.hybrid
              : ResponseMode.documentGrounded;
        } else if (plan.explicitDocRequest) {
          responseMode = ResponseMode.notFoundInDocument;
        } else {
          // Documents enrich, never restrict: answer naturally from general knowledge.
          responseMode = ResponseMode.general;
        }
      } else {
        responseMode = plan.isHybrid
            ? ResponseMode.hybrid
            : ResponseMode.documentGrounded;
      }
    }

    // 4. Build neighbor-aware grounded context when applicable
    final contextBuffer = StringBuffer();
    if (results.isNotEmpty) {
      for (final r in results) {
        final docTitle = ArabicTextNormalizer.fix(r['document_title'] as String? ?? '');
        final rawBody = (r['expanded_content'] as String?) ?? (r['content'] as String? ?? '');
        final chunkContent = ArabicTextNormalizer.fix(rawBody);
        contextBuffer.writeln('[المستند: $docTitle - صفحة: ${r['page_start']}]');
        contextBuffer.writeln(chunkContent);
        contextBuffer.writeln();
      }
    } else if (carryoverContext != null) {
      contextBuffer.writeln(carryoverContext);
    }

    final contextText = contextBuffer.toString().trim();
    final fullPrompt = contextText.isNotEmpty
        ? 'Context:\n$contextText\n\nQuestion:\n$question\n\nAnswer:'
        : question;

    // 5. Retrieve relevant older turns separately so they are never sliced off by recentHistory window
    final olderHits = ConversationContextManager.retrieveRelevantOlderMessages(
      query: question,
      allMessages: previousMessages,
      maxHits: 2,
    );
    final allowedPageNumbers = results
        .map((r) => r['page_start'])
        .whereType<int>()
        .toSet();

    // 6. Stream Answer from selected local model
    final streamedText = StringBuffer();
    LLMGenerationResult? llmResult;
    await for (final ev in _llmService.generateStreamWithMetadata(
      prompt: fullPrompt,
      style: style,
      chatHistory: snapshot.recentHistory,
      olderHistory: olderHits,
      question: question,
      contextText: contextText,
      responseMode: responseMode,
      conversationSummary: snapshot.rollingSummary,
      activeTopic: snapshot.activeTopic,
      followUpHint: plan.followUpHint,
      documentDigest: documentDigest,
      modelId: modelId,
      allowedPageNumbers: allowedPageNumbers,
    )) {
      if (ev.delta != null) {
        streamedText.write(ev.delta);
        yield RagStreamEvent(partialText: ArabicTextNormalizer.fix(streamedText.toString()));
      }
      if (ev.finalResult != null) {
        llmResult = ev.finalResult;
      }
    }

    final result = llmResult!;
    final answerText = ArabicTextNormalizer.fix(result.text);

    final assistantMsgId = _uuid.v4();
    final sources = results.map((r) => MessageSourceEntity(
      id: _uuid.v4(),
      messageId: assistantMsgId,
      chunkId: r['chunk_id'] as String,
      documentId: r['document_id'] as String,
      documentTitle: ArabicTextNormalizer.fix(r['document_title'] as String? ?? ''),
      pageNumber: r['page_start'] as int,
      relevanceScore: (r['score'] as double),
      quotedText: ArabicTextNormalizer.fix(r['content'] as String? ?? '').takeSnippet(180),
    )).toList();

    final assistantMsg = MessageEntity(
      id: assistantMsgId,
      conversationId: conversationId,
      role: 'assistant',
      content: answerText,
      status: result.usedRealLlm ? 'completed_llm' : 'fallback_offline',
      modelId: result.modelId ?? modelId,
      modelName: result.runtimeLabel,
      responseMode: responseMode.name,
      createdAt: DateTime.now().toUtc(),
      sources: sources,
    );
    await _convRepo.insertMessage(assistantMsg);

    // 7. Persist updated rolling summary, active topic, entities, and mode
    final allMessagesAfterTurn = [...previousMessages, userMsg, assistantMsg];
    final updatedState = ConversationContextManager.computeUpdatedState(
      previous: snapshot,
      allMessagesAfterTurn: allMessagesAfterTurn,
      userQuestion: question,
      assistantAnswer: answerText,
      responseMode: responseMode.name,
      isTopicTurn: !plan.isConversational && !plan.isFollowUp,
    );
    await _convRepo.updateConversationContextState(
      conversationId,
      rollingSummary: updatedState['rollingSummary'],
      activeTopic: updatedState['activeTopic'],
      keyEntities: updatedState['keyEntities'],
      lastMode: updatedState['lastMode'],
    );

    yield RagStreamEvent(completedMessage: assistantMsg);
  }
}

extension StringSnippetExtension on String {
  String takeSnippet(int maxChars) {
    if (length <= maxChars) return this;
    return '${substring(0, maxChars)}...';
  }
}
