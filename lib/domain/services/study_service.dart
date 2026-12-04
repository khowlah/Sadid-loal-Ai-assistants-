import 'dart:math';
import 'package:uuid/uuid.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../data/repositories/achievement_repository.dart';
import '../../data/repositories/document_repository.dart';
import '../../data/repositories/study_repository.dart';
import '../../domain/contracts/contracts.dart';
import '../../domain/entities/achievement_entity.dart';
import '../../domain/entities/study_entity.dart';

class StudyService implements StudyServiceContract {
  final StudyRepository _studyRepo;
  final DocumentRepository _docRepo;
  final AchievementRepository _achievementRepo;
  final Uuid _uuid = const Uuid();

  StudyService({
    StudyRepository? studyRepo,
    DocumentRepository? docRepo,
    AchievementRepository? achievementRepo,
  })  : _studyRepo = studyRepo ?? StudyRepository(),
        _docRepo = docRepo ?? DocumentRepository(),
        _achievementRepo = achievementRepo ?? AchievementRepository();

  @override
  Future<QuizEntity> generateQuiz({
    required String documentId,
    int questionCount = 5,
    QuizDifficulty difficulty = QuizDifficulty.medium,
  }) async {
    final doc = await _docRepo.getDocumentById(documentId);
    final chunks = await _docRepo.getChunksForDocument(documentId);

    if (chunks.isEmpty) {
      throw Exception('لا توجد مقاطع معالجة في هذا المستند لتوليد الاختبار.');
    }

    final quizId = _uuid.v4();
    final List<QuizQuestionEntity> questions = [];
    final random = Random();

    final int targetCount = min(questionCount, chunks.length);
    // Shuffle chunks to pick diverse sections
    final shuffledChunks = List.of(chunks)..shuffle(random);

    for (int i = 0; i < targetCount; i++) {
      final chunk = shuffledChunks[i];
      final cleanChunkContent = ArabicTextNormalizer.fix(chunk.content);
      final qId = _uuid.v4();
      final sentences = cleanChunkContent
          .split(RegExp(r'(?<=[.!?؟\n])\s+'))
          .where((s) => s.trim().length > 15)
          .toList();

      final keySentence = sentences.isNotEmpty ? sentences.first.trim() : cleanChunkContent.trim();

      // Alternate question types: MCQ and True/False
      if (i % 2 == 0) {
        // Multiple Choice Question
        final qText = 'بناءً على صفحة ${chunk.pageStart}، ما هي النقطة الأساسية المتعلقة بـ "${_extractConcept(keySentence)}"؟';
        final correctAnswer = keySentence.length > 80 ? '${keySentence.substring(0, 80)}...' : keySentence;

        final options = [
          QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: correctAnswer, isCorrect: true, optionOrder: 0),
          QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: 'مفهوم عام غير مرتبط بمحتوى هذا الفصل.', isCorrect: false, optionOrder: 1),
          QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: 'عكس ما ورد تماماً في النص الدراسي.', isCorrect: false, optionOrder: 2),
          QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: 'تطبيق تجريبي لم يُذكر في هذا المستند.', isCorrect: false, optionOrder: 3),
        ]..shuffle(random);

        questions.add(QuizQuestionEntity(
          id: qId,
          quizId: quizId,
          questionText: qText,
          questionType: QuestionType.multipleChoice,
          correctAnswer: correctAnswer,
          explanation: 'المصدر من صفحة ${chunk.pageStart}: "$keySentence"',
          difficulty: difficulty,
          sourceChunkId: chunk.id,
          sourcePageNumber: chunk.pageStart,
          questionOrder: i,
          options: options,
        ));
      } else {
        // True / False Question
        final qText = 'هل العبارة التالية صحيحة وفقاً للمستند (صفحة ${chunk.pageStart}):\n"$keySentence"؟';
        questions.add(QuizQuestionEntity(
          id: qId,
          quizId: quizId,
          questionText: qText,
          questionType: QuestionType.trueFalse,
          correctAnswer: 'صحيح',
          explanation: 'العبارة مذكورة بشكل صريح في صفحة ${chunk.pageStart}.',
          difficulty: difficulty,
          sourceChunkId: chunk.id,
          sourcePageNumber: chunk.pageStart,
          questionOrder: i,
          options: [
            QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: 'صحيح', isCorrect: true, optionOrder: 0),
            QuizOptionEntity(id: _uuid.v4(), questionId: qId, optionText: 'خطأ', isCorrect: false, optionOrder: 1),
          ],
        ));
      }
    }

    final quiz = QuizEntity(
      id: quizId,
      title: 'اختبار: ${ArabicTextNormalizer.fix(doc?.title ?? "مستند دراسي")}',
      documentId: documentId,
      createdAt: DateTime.now().toUtc(),
      difficulty: difficulty,
      questionCount: questions.length,
      questions: questions,
    );

    await _studyRepo.saveQuiz(quiz);
    return quiz;
  }

  @override
  Future<QuizAttemptEntity> submitQuizAttempt({
    required String quizId,
    required Map<String, String> userAnswers,
    required int durationSeconds,
  }) async {
    final questions = await _studyRepo.getQuestionsForQuiz(quizId);
    int correctCount = 0;
    final attemptId = _uuid.v4();
    final List<QuizAnswerEntity> answerEntities = [];

    for (final q in questions) {
      final userSelected = userAnswers[q.id] ?? '';
      final isCorrect = userSelected.trim() == q.correctAnswer.trim();
      if (isCorrect) correctCount++;

      answerEntities.add(QuizAnswerEntity(
        id: _uuid.v4(),
        attemptId: attemptId,
        questionId: q.id,
        selectedAnswer: userSelected,
        isCorrect: isCorrect,
        answeredAt: DateTime.now().toUtc(),
      ));
    }

    final double score = questions.isNotEmpty ? (correctCount / questions.length) * 100.0 : 0.0;
    final attempt = QuizAttemptEntity(
      id: attemptId,
      quizId: quizId,
      startedAt: DateTime.now().toUtc().subtract(Duration(seconds: durationSeconds)),
      completedAt: DateTime.now().toUtc(),
      totalQuestions: questions.length,
      correctAnswers: correctCount,
      score: score,
      durationSeconds: durationSeconds,
    );

    await _studyRepo.recordQuizAttempt(attempt, answerEntities);

    // Record Achievement Events
    await _achievementRepo.recordEvent(AchievementEventEntity(
      id: _uuid.v4(),
      eventType: 'firstStep',
      referenceId: attemptId,
      eventDetails: 'أكمل اختباراً بنتيجة ${score.toStringAsFixed(1)}%',
      createdAt: DateTime.now().toUtc(),
    ));

    if (score >= 99.9) {
      await _achievementRepo.recordEvent(AchievementEventEntity(
        id: _uuid.v4(),
        eventType: 'brightMind',
        referenceId: attemptId,
        eventDetails: 'حقق علامة كاملة 100% في الاختبار!',
        createdAt: DateTime.now().toUtc(),
      ));
    }

    return attempt;
  }

  final Map<String, Map<String, bool>> _dailyAnsweredBySession = {};

  @override
  Future<List<FlashcardEntity>> generateFlashcards({
    required String documentId,
    int count = 10,
  }) async {
    final chunks = await _docRepo.getChunksForDocument(documentId);
    final existingCards = await _studyRepo.getAllFlashcards(documentId: documentId);
    final existingChunkIds = existingCards
        .map((c) => c.sourceChunkId)
        .whereType<String>()
        .toSet();

    // Prefer chunks not yet turned into flashcards; if all used, shuffle for variety
    final unusedChunks = chunks.where((c) => !existingChunkIds.contains(c.id)).toList();
    final candidateChunks = unusedChunks.isNotEmpty ? unusedChunks : (List.of(chunks)..shuffle());

    final List<FlashcardEntity> cards = [];
    final targetCount = min(count, candidateChunks.length);

    for (int i = 0; i < targetCount; i++) {
      final chunk = candidateChunks[i];
      final cleanChunkContent = ArabicTextNormalizer.fix(chunk.content);
      final sentences = cleanChunkContent
          .split(RegExp(r'(?<=[.!?؟\n])\s+'))
          .where((s) => s.trim().length > 15)
          .toList();

      if (sentences.isEmpty) continue;

      final keySentence = sentences.first.trim();
      final concept = _extractConcept(keySentence);

      cards.add(FlashcardEntity(
        id: _uuid.v4(),
        documentId: documentId,
        sourceChunkId: chunk.id,
        frontText: 'ما هو المقصود بـ "$concept" في هذا السياق؟',
        backText: '$keySentence\n\n(مرجع: صفحة ${chunk.pageStart})',
        sourcePageNumber: chunk.pageStart,
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
        nextReviewAt: DateTime.now().toUtc().add(const Duration(days: 1)),
      ));
    }

    if (cards.isNotEmpty) {
      await _studyRepo.insertFlashcards(cards);
    }
    return cards;
  }

  @override
  Future<void> reviewFlashcard({
    required String flashcardId,
    required int rating, // 1 to 5
  }) async {
    final allCards = await _studyRepo.getAllFlashcards();
    final matches = allCards.where((c) => c.id == flashcardId);
    if (matches.isEmpty) return;
    final card = matches.first;

    // SM-2 Spaced Repetition Algorithm
    int repetitions = card.repetitions;
    double easeFactor = card.easeFactor;
    int interval = card.intervalDays;

    if (rating >= 3) {
      if (repetitions == 0) {
        interval = 1;
      } else if (repetitions == 1) {
        interval = 6;
      } else {
        interval = (interval * easeFactor).round();
      }
      repetitions++;
    } else {
      repetitions = 0;
      interval = 1;
    }

    easeFactor = easeFactor + (0.1 - (5 - rating) * (0.08 + (5 - rating) * 0.02));
    if (easeFactor < 1.3) easeFactor = 1.3;

    final nextReview = DateTime.now().toUtc().add(Duration(days: interval));

    final updatedCard = FlashcardEntity(
      id: card.id,
      documentId: card.documentId,
      sourceChunkId: card.sourceChunkId,
      frontText: card.frontText,
      backText: card.backText,
      sourcePageNumber: card.sourcePageNumber,
      createdAt: card.createdAt,
      updatedAt: DateTime.now().toUtc(),
      intervalDays: interval,
      repetitions: repetitions,
      easeFactor: easeFactor,
      nextReviewAt: nextReview,
    );

    final review = FlashcardReview(
      id: _uuid.v4(),
      flashcardId: card.id,
      reviewedAt: DateTime.now().toUtc(),
      recallRating: rating,
      previousInterval: card.intervalDays,
      nextInterval: interval,
      nextReviewAt: nextReview,
      wasCorrect: rating >= 3,
    );

    await _studyRepo.updateFlashcardReview(updatedCard, review);

    // Record review achievement event
    await _achievementRepo.recordEvent(AchievementEventEntity(
      id: _uuid.v4(),
      eventType: 'reviewHero',
      referenceId: flashcardId,
      eventDetails: 'أكمل مراجعة بطاقة بتقييم $rating نجوم',
      createdAt: DateTime.now().toUtc(),
    ));
  }

  @override
  Future<List<FlashcardEntity>> getDueFlashcards() async {
    return await _studyRepo.getDueFlashcards();
  }

  @override
  Future<DailyStudySessionEntity> getOrGenerateDailyDose() async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final existing = await _studyRepo.getDailySession(today);
    if (existing != null) return existing;

    // Create 3 diverse questions for the day
    final allCards = await _studyRepo.getAllFlashcards();
    final docs = await _docRepo.getAllDocuments();
    final List<DailyStudyQuestionEntity> questions = [];
    final sessionId = _uuid.v4();

    if (allCards.isNotEmpty) {
      // Question 1: Flashcard review question
      final card = allCards.first;
      questions.add(DailyStudyQuestionEntity(
        id: _uuid.v4(),
        sessionId: sessionId,
        questionText: card.frontText,
        questionType: QuestionType.multipleChoice,
        correctAnswer: card.backText.length > 60 ? '${card.backText.substring(0, 60)}...' : card.backText,
        explanation: 'تم استخراجه من بطاقاتك الدراسية (صفحة ${card.sourcePageNumber})',
        sourcePageNumber: card.sourcePageNumber,
        questionOrder: 0,
        options: [
          card.backText.length > 60 ? '${card.backText.substring(0, 60)}...' : card.backText,
          'إجابة غير دقيقة.',
          'تخمين بديل.',
        ]..shuffle(),
      ));
    }

    if (docs.isNotEmpty) {
      final docChunks = await _docRepo.getChunksForDocument(docs.first.id);
      if (docChunks.length > 1) {
        final c1 = docChunks[1];
        final cleanDocTitle = ArabicTextNormalizer.fix(docs.first.title);
        final cleanSnippet = ArabicTextNormalizer.fix(c1.content).takeSnippet(80);
        questions.add(DailyStudyQuestionEntity(
          id: _uuid.v4(),
          sessionId: sessionId,
          questionText: 'هل العبارة الآتية من مستند "$cleanDocTitle" صحيحة؟\n"$cleanSnippet"',
          questionType: QuestionType.trueFalse,
          correctAnswer: 'صحيح',
          explanation: 'مذكورة في الصفحة ${c1.pageStart}.',
          sourcePageNumber: c1.pageStart,
          questionOrder: 1,
          options: ['صحيح', 'خطأ'],
        ));
      }
    }

    // Default safety question if no docs exist yet
    if (questions.isEmpty) {
      questions.add(DailyStudyQuestionEntity(
        id: _uuid.v4(),
        sessionId: sessionId,
        questionText: 'ما هي الخطوة الأولى للبدء في استخدام رفيقك الدراسي "سديد"؟',
        questionType: QuestionType.multipleChoice,
        correctAnswer: 'رفع ملف PDF دراسي من صفحة مكتبتي.',
        explanation: 'سديد يقوم بتحليل مستنداتك واستخراج المفاهيم منها محلياً.',
        sourcePageNumber: 1,
        questionOrder: 0,
        options: [
          'رفع ملف PDF دراسي من صفحة مكتبتي.',
          'الاتصال بالإنترنت بشكل دائم.',
          'إنشاء حساب سحابي خارجي.',
        ]..shuffle(),
      ));
    }

    final newSession = DailyStudySessionEntity(
      id: sessionId,
      sessionDate: today,
      status: 'pending',
      createdAt: DateTime.now().toUtc(),
      totalQuestions: questions.length,
      questions: questions,
    );

    await _studyRepo.saveDailySession(newSession);
    return newSession;
  }

  @override
  Future<void> completeDailyDoseQuestion({
    required String sessionId,
    required String questionId,
    required String userAnswer,
  }) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final session = await _studyRepo.getDailySession(today);
    if (session == null || session.status == 'completed') return;

    final qMatches = session.questions.where((item) => item.id == questionId);
    if (qMatches.isEmpty) return;
    final q = qMatches.first;

    final answeredMap = _dailyAnsweredBySession.putIfAbsent(session.id, () => {});
    if (answeredMap.containsKey(questionId)) return; // Prevent double scoring

    final bool isCorrect = q.correctAnswer.trim() == userAnswer.trim();
    answeredMap[questionId] = isCorrect;

    final int newCorrect = min(
      session.totalQuestions,
      session.correctAnswers + (isCorrect ? 1 : 0),
    );
    final bool isDone = answeredMap.length >= session.questions.length;

    final updated = DailyStudySessionEntity(
      id: session.id,
      sessionDate: session.sessionDate,
      status: isDone ? 'completed' : 'in_progress',
      createdAt: session.createdAt,
      completedAt: isDone ? DateTime.now().toUtc() : null,
      totalQuestions: session.totalQuestions,
      correctAnswers: newCorrect,
      questions: session.questions,
    );

    await _studyRepo.updateDailySession(updated);

    if (isDone) {
      await _achievementRepo.recordEvent(AchievementEventEntity(
        id: _uuid.v4(),
        eventType: 'perseverant',
        referenceId: session.id,
        eventDetails: 'أكمل الجرعة اليومية بنجاح!',
        createdAt: DateTime.now().toUtc(),
      ));
    }
  }

  String _extractConcept(String sentence) {
    final words = sentence.split(' ');
    if (words.length <= 4) return sentence;
    return words.take(4).join(' ');
  }
}

extension StudyStringSnippetExtension on String {
  String takeSnippet(int maxChars) {
    if (length <= maxChars) return this;
    return '${substring(0, maxChars)}...';
  }
}
