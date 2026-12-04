import 'dart:io';
import '../entities/document_entity.dart';
import '../entities/conversation_entity.dart';
import '../entities/study_entity.dart';
import '../entities/achievement_entity.dart';

abstract class DocumentProcessingContract {
  Future<DocumentEntity> importDocument(File sourceFile, {String? customTitle});
  Future<void> processDocument(String documentId, {void Function(double progress, String status)? onProgress});
  Future<void> deleteDocument(String documentId);
  Future<void> reprocessDocument(String documentId, {void Function(double progress, String status)? onProgress});
}

abstract class VectorStoreContract {
  Future<void> saveChunks(List<DocumentChunkEntity> chunks);
  Future<List<Map<String, dynamic>>> searchSimilar(
    List<double> queryEmbedding, {
    String? queryText,
    String? queryEmbeddingModelId,
    int topK = 3,
    double threshold = 0.20,
    List<String>? documentIds,
  });
  Future<void> deleteByDocumentId(String documentId);
}

abstract class EmbeddingServiceContract {
  Future<void> initialize();
  Future<List<double>> embedText(String text);
  Future<List<List<double>>> embedBatch(List<String> texts);
}

enum ResponseMode {
  general,
  documentGrounded,
  hybrid,
  notFoundInDocument,
}

class LLMGenerationResult {
  final String text;
  final bool usedRealLlm;
  final String runtimeLabel;
  final String? modelId;
  final String? errorReason;

  const LLMGenerationResult({
    required this.text,
    required this.usedRealLlm,
    required this.runtimeLabel,
    this.modelId,
    this.errorReason,
  });
}

abstract class LLMServiceContract {
  Future<void> initialize();
  Future<String> generate({
    required String prompt,
    ExplanationStyle style = ExplanationStyle.simple,
    List<Map<String, String>>? chatHistory,
    String? question,
    String? contextText,
    ResponseMode responseMode = ResponseMode.general,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    String? modelId,
  });
  Future<LLMGenerationResult> generateWithMetadata({
    required String prompt,
    ExplanationStyle style = ExplanationStyle.simple,
    List<Map<String, String>>? chatHistory,
    String? question,
    String? contextText,
    ResponseMode responseMode = ResponseMode.general,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    String? modelId,
  });
  Future<bool> isReady();
}

abstract class RAGServiceContract {
  Future<MessageEntity> askQuestion({
    required String conversationId,
    required String question,
    List<String>? documentIds,
    bool includeAllLibraryDocs = false,
    String? modelId,
    ExplanationStyle style = ExplanationStyle.simple,
  });
  Future<List<MessageSourceEntity>> retrieveSources(String question, {List<String>? documentIds});
}

abstract class StudyServiceContract {
  Future<QuizEntity> generateQuiz({
    required String documentId,
    int questionCount = 5,
    QuizDifficulty difficulty = QuizDifficulty.medium,
  });
  Future<QuizAttemptEntity> submitQuizAttempt({
    required String quizId,
    required Map<String, String> userAnswers,
    required int durationSeconds,
  });
  Future<List<FlashcardEntity>> generateFlashcards({
    required String documentId,
    int count = 10,
  });
  Future<void> reviewFlashcard({
    required String flashcardId,
    required int rating, // 1 to 5
  });
  Future<List<FlashcardEntity>> getDueFlashcards();
  Future<DailyStudySessionEntity> getOrGenerateDailyDose();
  Future<void> completeDailyDoseQuestion({
    required String sessionId,
    required String questionId,
    required String userAnswer,
  });
}

abstract class AchievementServiceContract {
  Future<void> recordEvent({
    required String eventType,
    required String referenceId,
    String? details,
  });
  Future<List<StickerEntity>> getAllStickers();
  Future<List<StickerEntity>> checkAndAwardAchievements();
}
