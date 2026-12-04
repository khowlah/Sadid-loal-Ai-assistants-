import '../../domain/entities/document_entity.dart';
import '../embeddings/local_embedding_service.dart';
import '../llm/offline_dialogue_engine.dart';
import 'conversation_context_manager.dart';

/// Structured orchestration plan for a single user turn.
class OrchestrationPlan {
  final DialogIntent intent;
  final bool explicitDocRequest;
  final bool isConversational;
  final bool isFollowUp;
  final bool isHybrid;
  final bool shouldRetrieve;
  final String effectiveQuery;
  final List<String> subQueries;
  final int topK;
  final String? followUpHint;

  const OrchestrationPlan({
    required this.intent,
    required this.explicitDocRequest,
    required this.isConversational,
    required this.isFollowUp,
    required this.isHybrid,
    required this.shouldRetrieve,
    required this.effectiveQuery,
    required this.subQueries,
    required this.topK,
    this.followUpHint,
  });
}

/// Intelligent Query Orchestrator that coordinates conversation context,
/// intent signals, and optional document retrieval without ever restricting
/// the conversational LLM to document-only answers.
class QueryOrchestrator {
  static Future<OrchestrationPlan> plan({
    required String question,
    required ConversationContextSnapshot snapshot,
    required bool hasScopedDocs,
    required ExplanationStyle style,
    LocalEmbeddingService? embeddingService,
  }) async {
    final intent = await OfflineDialogueEngine.classifyIntentSemantic(
      question,
      hasHistory: snapshot.hasHistory,
      embeddingService: embeddingService,
    );

    final explicitDocRequest = OfflineDialogueEngine.isExplicitDocumentRequest(question);
    final isConversational =
        OfflineDialogueEngine.isConversationalIntent(intent) && !explicitDocRequest;

    final isFollowUp = intent == DialogIntent.followUp ||
        intent == DialogIntent.clarification ||
        intent == DialogIntent.exampleRequest ||
        intent == DialogIntent.summarize;

    final isHybrid = OfflineDialogueEngine.isHybridRequest(question, style);
    final followUpHint = isFollowUp
        ? ConversationContextManager.resolveFollowUpHint(question, snapshot)
        : null;

    // Skip retrieval when:
    // 1. No documents are in scope for this conversation/request, OR
    // 2. The message is purely conversational (greeting, thanks, small talk, etc.), OR
    // 3. The user is following up on a general-knowledge turn without asking about a file.
    final shouldRetrieve = hasScopedDocs &&
        !isConversational &&
        !(isFollowUp && snapshot.lastMode == 'general' && !explicitDocRequest);

    final topicAnchor = snapshot.lastTopicUserQuestion ?? snapshot.activeTopic;
    final effectiveQuery = (isFollowUp && topicAnchor != null && topicAnchor.isNotEmpty)
        ? '$topicAnchor $question'
        : question;

    final topK = (intent == DialogIntent.comparison ||
            intent == DialogIntent.reasoning ||
            intent == DialogIntent.summarize ||
            style == ExplanationStyle.compare ||
            style == ExplanationStyle.summarize)
        ? 4
        : 3;

    final subQueries = _extractSubQueries(effectiveQuery, intent);

    return OrchestrationPlan(
      intent: intent,
      explicitDocRequest: explicitDocRequest,
      isConversational: isConversational,
      isFollowUp: isFollowUp,
      isHybrid: isHybrid,
      shouldRetrieve: shouldRetrieve,
      effectiveQuery: effectiveQuery,
      subQueries: subQueries,
      topK: topK,
      followUpHint: followUpHint,
    );
  }

  /// Splits comparison/relationship/reasoning questions into sub-queries so
  /// multi-concept questions retrieve evidence for both concepts.
  static List<String> _extractSubQueries(String query, DialogIntent intent) {
    if (intent != DialogIntent.comparison && intent != DialogIntent.reasoning) {
      return [query];
    }
    final cleaned = query
        .replaceAll(
          RegExp(
            r'(?:ما العلاقة بين|قارن بين|الفرق بين|مقارنة بين|compare|difference between|relationship between)',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    final parts = cleaned
        .split(RegExp(r'\s+(?:و|مع|بين|and|vs\.?|versus)\s+', caseSensitive: false))
        .map((p) => p.trim())
        .where((p) => p.length >= 3)
        .toList();
    if (parts.length >= 2) {
      return [query, ...parts.take(2)];
    }
    return [query];
  }
}
