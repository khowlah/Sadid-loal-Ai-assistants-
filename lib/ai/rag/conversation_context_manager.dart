import '../../core/utils/arabic_linguistics.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../domain/entities/conversation_entity.dart';

/// Compact 3-tier conversation memory snapshot for a single conversationId.
/// Tier 1: Recent verbatim turns (up to [recentWindowSize] messages)
/// Tier 2: Rolling summary of older turns (when history exceeds [recentWindowSize])
/// Tier 3: Active topic, extracted key entities/list items, and last response mode
class ConversationContextSnapshot {
  final List<Map<String, String>> recentHistory;
  final String? rollingSummary;
  final String? activeTopic;
  final String? keyEntities;
  final String lastMode;
  final String? lastAssistantMessage;
  final String? lastSourceContext;
  final String? lastTopicUserQuestion;

  const ConversationContextSnapshot({
    required this.recentHistory,
    this.rollingSummary,
    this.activeTopic,
    this.keyEntities,
    this.lastMode = 'general',
    this.lastAssistantMessage,
    this.lastSourceContext,
    this.lastTopicUserQuestion,
  });

  bool get hasHistory => recentHistory.isNotEmpty;
}

class ConversationContextManager {
  static const int recentWindowSize = 6;
  static const int maxSummaryChars = 650;

  /// Builds an isolated context snapshot for [conversation] and its [messages].
  static ConversationContextSnapshot buildSnapshot({
    ConversationEntity? conversation,
    required List<MessageEntity> messages,
    required bool Function(String content) isTopicMessage,
  }) {
    final dialogueMsgs = messages
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .toList();

    final recent = dialogueMsgs.length > recentWindowSize
        ? dialogueMsgs.sublist(dialogueMsgs.length - recentWindowSize)
        : dialogueMsgs;

    final formattedRecent = recent
        .map((m) => {
              'role': m.role,
              'content': ArabicTextNormalizer.fix(m.content),
            })
        .toList();

    String? lastAssistantMessage;
    String? lastSourceContext;
    String? lastTopicUserQuestion;

    for (int i = dialogueMsgs.length - 1; i >= 0; i--) {
      final msg = dialogueMsgs[i];
      if (lastAssistantMessage == null && msg.role == 'assistant') {
        lastAssistantMessage = ArabicTextNormalizer.fix(msg.content);
        if (msg.sources.isNotEmpty) {
          lastSourceContext = msg.sources
              .map((s) =>
                  '[المستند: ${ArabicTextNormalizer.fix(s.documentTitle)} - صفحة: ${s.pageNumber}]\n${ArabicTextNormalizer.fix(s.quotedText ?? '')}')
              .where((t) => t.isNotEmpty)
              .join('\n\n');
        }
      }
      if (lastTopicUserQuestion == null &&
          msg.role == 'user' &&
          isTopicMessage(msg.content)) {
        lastTopicUserQuestion = ArabicTextNormalizer.fix(msg.content);
      }
      if (lastAssistantMessage != null && lastTopicUserQuestion != null) break;
    }

    String? rollingSummary = conversation?.rollingSummary;
    if (dialogueMsgs.length > recentWindowSize &&
        (rollingSummary == null || rollingSummary.trim().isEmpty)) {
      final older = dialogueMsgs.sublist(0, dialogueMsgs.length - recentWindowSize);
      rollingSummary = _buildExtractiveSummary(older);
    }

    return ConversationContextSnapshot(
      recentHistory: formattedRecent,
      rollingSummary: rollingSummary,
      activeTopic: conversation?.activeTopic ?? lastTopicUserQuestion,
      keyEntities: conversation?.keyEntities,
      lastMode: conversation?.lastMode ?? 'general',
      lastAssistantMessage: lastAssistantMessage,
      lastSourceContext: lastSourceContext,
      lastTopicUserQuestion: lastTopicUserQuestion,
    );
  }

  /// Updates the rolling summary, active topic, and numbered/key entities after a turn.
  static Map<String, String?> computeUpdatedState({
    required ConversationContextSnapshot previous,
    required List<MessageEntity> allMessagesAfterTurn,
    required String userQuestion,
    required String assistantAnswer,
    required String responseMode,
    required bool isTopicTurn,
  }) {
    final dialogueMsgs = allMessagesAfterTurn
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .toList();

    String? updatedSummary = previous.rollingSummary;
    if (dialogueMsgs.length > recentWindowSize) {
      final older = dialogueMsgs.sublist(0, dialogueMsgs.length - recentWindowSize);
      updatedSummary = _buildExtractiveSummary(older);
    }

    final updatedTopic = isTopicTurn
        ? _cleanSnippet(userQuestion, 140)
        : (previous.activeTopic ?? _cleanSnippet(userQuestion, 140));

    final extractedEntities = _extractKeyEntities(assistantAnswer);
    final updatedEntities = extractedEntities.isNotEmpty
        ? extractedEntities
        : previous.keyEntities;

    return {
      'rollingSummary': updatedSummary,
      'activeTopic': updatedTopic,
      'keyEntities': updatedEntities,
      'lastMode': responseMode,
    };
  }

  /// Resolves ordinal/anaphoric follow-ups (e.g., "النوع الثاني", "explain the second one")
  /// against [keyEntities] or [activeTopic] to produce a short disambiguation hint.
  static String? resolveFollowUpHint(
    String userQuery,
    ConversationContextSnapshot snapshot,
  ) {
    final entities = snapshot.keyEntities;
    if (entities != null && entities.isNotEmpty) {
      final items = entities.split(' | ').where((e) => e.trim().isNotEmpty).toList();
      final ordinalMap = <RegExp, int>{
        RegExp(r'(الأول|الاول|أول|اول|first|1st)'): 0,
        RegExp(r'(الثاني|ثاني|الثانية|ثانية|second|2nd)'): 1,
        RegExp(r'(الثالث|ثالث|الثالثة|ثالثة|third|3rd)'): 2,
        RegExp(r'(الرابع|رابع|الرابعة|رابعة|fourth|4th)'): 3,
        RegExp(r'(الأخير|الاخير|last)'): items.length - 1,
      };
      for (final entry in ordinalMap.entries) {
        if (entry.key.hasMatch(userQuery) &&
            entry.value >= 0 &&
            entry.value < items.length) {
          return 'المقصود من الإشارة: ${items[entry.value]}';
        }
      }
    }

    if (snapshot.activeTopic != null && snapshot.activeTopic!.trim().isNotEmpty) {
      return 'الموضوع الجاري: ${snapshot.activeTopic}';
    }
    return null;
  }

  static String _buildExtractiveSummary(List<MessageEntity> olderMessages) {
    final parts = <String>[];
    for (final msg in olderMessages) {
      final clean = _cleanSnippet(ArabicTextNormalizer.fix(msg.content), 90);
      if (clean.isEmpty) continue;
      final label = msg.role == 'user' ? 'الطالب' : 'سديد';
      parts.add('$label: $clean');
    }

    if (parts.isEmpty) return '';

    // Keep the most informative earlier + latest older turns within maxSummaryChars
    final buffer = StringBuffer();
    for (int i = parts.length - 1; i >= 0; i--) {
      final candidate = parts[i];
      if (buffer.length + candidate.length + 3 > maxSummaryChars) break;
      if (buffer.isNotEmpty) {
        final prev = buffer.toString();
        buffer.clear();
        buffer.write('$candidate؛ $prev');
      } else {
        buffer.write(candidate);
      }
    }
    return buffer.toString().trim();
  }

  static String _extractKeyEntities(String assistantAnswer) {
    final lines = assistantAnswer.split('\n');
    final items = <String>[];
    final numberedRegex = RegExp(r'^\s*(?:\d+[.)\-:]|[•\-*])\s*(.+)$');
    for (final line in lines) {
      final match = numberedRegex.firstMatch(line.trim());
      if (match != null) {
        final item = _cleanSnippet(match.group(1) ?? '', 70);
        if (item.isNotEmpty) items.add(item);
      }
      if (items.length >= 5) break;
    }
    return items.join(' | ');
  }

  static String _cleanSnippet(String text, int maxLen) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= maxLen) return normalized;
    return '${normalized.substring(0, maxLen).trim()}...';
  }

  /// Retrieves up to [maxHits] older messages (outside the recent window) that
  /// lexically match [query] so long conversations can recall earlier details.
  static List<Map<String, String>> retrieveRelevantOlderMessages({
    required String query,
    required List<MessageEntity> allMessages,
    int maxHits = 2,
  }) {
    final dialogueMsgs = allMessages
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .toList();
    if (dialogueMsgs.length <= recentWindowSize) return const [];

    final older = dialogueMsgs.sublist(0, dialogueMsgs.length - recentWindowSize);
    final queryTerms = ArabicLinguistics.expandQuery(query);
    if (queryTerms.isEmpty) return const [];

    final scored = <({int index, MessageEntity msg, double score})>[];
    for (int i = 0; i < older.length; i++) {
      final msg = older[i];
      final score = ArabicLinguistics.scoreText(queryTerms, msg.content);
      if (score >= 0.25) {
        scored.add((index: i, msg: msg, score: score));
      }
    }
    scored.sort((a, b) => b.score.compareTo(a.score));

    // Pick top hits by relevance, then restore chronological order.
    final selected = scored.take(maxHits).toList()
      ..sort((a, b) => a.index.compareTo(b.index));

    return selected
        .map((e) => {
              'role': e.msg.role,
              'content': _cleanSnippet(ArabicTextNormalizer.fix(e.msg.content), 260),
            })
        .toList();
  }

  /// Conservative token estimator for mixed Arabic/English text.
  /// Arabic characters typically tokenize at ~1.8-2.2 chars/token in Qwen/Gemma/Llama;
  /// Latin text averages ~3.5-4 chars/token.
  static int estimateTokens(String text) {
    if (text.isEmpty) return 0;
    final arabicChars = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final otherChars = text.length - arabicChars;
    return (arabicChars / 1.8).ceil() + (otherChars / 3.5).ceil() + 4;
  }

  /// Truncates [text] cleanly at line or sentence boundaries to stay within [maxTokens].
  static String fitTextToTokenBudget(String text, int maxTokens) {
    if (maxTokens <= 0 || text.isEmpty) return '';
    if (estimateTokens(text) <= maxTokens) return text;

    final ratio = maxTokens / estimateTokens(text);
    int targetChars = (text.length * ratio * 0.92).floor().clamp(0, text.length);
    if (targetChars <= 20) return '';

    var sliced = text.substring(0, targetChars);
    final lastNewline = sliced.lastIndexOf('\n');
    final lastPeriod = sliced.lastIndexOf(RegExp(r'[.!?؟]'));
    final cutAt = lastNewline > targetChars * 0.6
        ? lastNewline
        : (lastPeriod > targetChars * 0.6 ? lastPeriod + 1 : targetChars);

    return '${text.substring(0, cutAt).trim()}\n...';
  }
}
