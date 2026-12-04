import 'package:flutter/material.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../data/repositories/document_repository.dart';
import '../../data/repositories/study_repository.dart';
import '../../domain/entities/document_entity.dart';
import '../../domain/entities/study_entity.dart';
import '../../domain/services/study_service.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_ui_components.dart';

class SmartStudyScreen extends StatefulWidget {
  const SmartStudyScreen({super.key});

  @override
  State<SmartStudyScreen> createState() => _SmartStudyScreenState();
}

class _SmartStudyScreenState extends State<SmartStudyScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final StudyService _studyService = StudyService();
  final DocumentRepository _docRepo = DocumentRepository();
  final StudyRepository _studyRepo = StudyRepository();

  List<DocumentEntity> _documents = [];
  List<QuizEntity> _quizzes = [];
  List<FlashcardEntity> _flashcards = [];
  DailyStudySessionEntity? _dailySession;

  // Active Quiz State
  QuizEntity? _activeQuiz;
  final Map<String, String> _userAnswers = {};
  final Map<String, String> _dailyUserAnswers = {};
  QuizAttemptEntity? _lastAttempt;
  bool _isGenerating = false;

  // Flashcard Flip State
  int _currentCardIndex = 0;
  bool _isCardFlipped = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadAllStudyData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAllStudyData() async {
    try {
      final docs = await _docRepo.getAllDocuments();
      final quizzes = await _studyRepo.getAllQuizzes();
      final cards = await _studyService.getDueFlashcards();
      final allCards = await _studyRepo.getAllFlashcards();
      final daily = await _studyService.getOrGenerateDailyDose();

      if (mounted) {
        final updatedCards = cards.isNotEmpty ? cards : allCards;
        setState(() {
          _documents = docs
              .where((d) => d.processingStatus == ProcessingStatus.completed)
              .toList();
          _quizzes = quizzes;
          _flashcards = updatedCards;
          if (_flashcards.isEmpty) {
            _currentCardIndex = 0;
          } else if (_currentCardIndex >= _flashcards.length) {
            _currentCardIndex = _flashcards.length - 1;
          }
          _dailySession = daily;
        });
      }
    } catch (_) {
      // Preserve clean empty UI state if local storage isn't ready
    }
  }

  Future<void> _generateQuiz(String docId) async {
    setState(() => _isGenerating = true);
    try {
      final quiz =
          await _studyService.generateQuiz(documentId: docId, questionCount: 4);
      await _loadAllStudyData();
      if (!mounted) return;
      setState(() {
        _activeQuiz = quiz;
        _userAnswers.clear();
        _lastAttempt = null;
        _isGenerating = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isGenerating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر إنشاء الاختبار: $e')),
        );
      }
    }
  }

  Future<void> _submitActiveQuiz() async {
    if (_activeQuiz == null) return;
    final attempt = await _studyService.submitQuizAttempt(
      quizId: _activeQuiz!.id,
      userAnswers: _userAnswers,
      durationSeconds: 60,
    );
    await _loadAllStudyData();
    if (!mounted) return;
    setState(() {
      _lastAttempt = attempt;
    });
  }

  Future<void> _generateFlashcards(String docId) async {
    setState(() => _isGenerating = true);
    try {
      await _studyService.generateFlashcards(documentId: docId, count: 6);
      await _loadAllStudyData();
      if (!mounted) return;
      setState(() {
        _currentCardIndex = 0;
        _isCardFlipped = false;
        _isGenerating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم توليد البطاقات التعليمية بنجاح!')),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isGenerating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ: $e')),
        );
      }
    }
  }

  Future<void> _rateCard(int rating) async {
    if (_flashcards.isEmpty || _currentCardIndex >= _flashcards.length) return;
    final card = _flashcards[_currentCardIndex];
    final wasLastCard = _currentCardIndex >= _flashcards.length - 1;
    await _studyService.reviewFlashcard(flashcardId: card.id, rating: rating);

    await _loadAllStudyData();
    if (!mounted) return;

    setState(() {
      _isCardFlipped = false;
      if (_flashcards.isEmpty) {
        _currentCardIndex = 0;
      } else if (wasLastCard || _currentCardIndex >= _flashcards.length) {
        _currentCardIndex = 0;
      } else {
        _currentCardIndex++;
      }
    });

    if (wasLastCard) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أحسنت! أكملت مراجعة هذه المجموعة.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('اختبر نفسك وراجع بذكاء', 'Smart Study & Quizzes')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: SadeedColors.hairlineBorder),
                bottom: BorderSide(color: SadeedColors.hairlineBorder),
              ),
              color: SadeedColors.purePaper,
            ),
            child: TabBar(
              controller: _tabController,
              tabs: [
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.quiz_outlined, size: 17),
                      const SizedBox(width: 6),
                      Text(s.t('الاختبارات', 'Quizzes')),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.style_outlined, size: 17),
                      const SizedBox(width: 6),
                      Text(s.t('البطاقات', 'Cards')),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bolt_rounded, size: 17),
                      const SizedBox(width: 6),
                      Text(s.t('اليومية', 'Daily')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: _isGenerating
          ? SadeedLoadingState(
              message: s.t(
                'جارٍ استخراج الأسئلة من ملفاتك الدراسية محلياً...',
                'Generating questions locally from your documents...',
              ),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildQuizzesTab(s),
                _buildFlashcardsTab(s),
                _buildDailyDoseTab(s),
              ],
            ),
    );
  }

  // ================= Quizzes Tab =================
  Widget _buildQuizzesTab(SadeedStrings s) {
    if (_activeQuiz != null) {
      return _buildActiveQuizView(s);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: SadeedColors.softSage,
            borderRadius: BorderRadius.circular(SadeedRadii.lg),
            border: Border.all(color: SadeedColors.sageBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    color: SadeedColors.deepForestGreen,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t(
                        'إنشاء اختبار جديد من مستنداتك',
                        'Generate a Quiz from Your Files',
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        color: SadeedColors.deepForestGreen,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                s.t(
                  'توليد أسئلة اختيار من متعدد وصح وخطأ مع تصحيح فوري وتوضيح الصفحة المصدر.',
                  'Creates multiple-choice and true/false questions with instant grading and page citations.',
                ),
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: SadeedColors.charcoalSecondary,
                ),
              ),
              const SizedBox(height: 14),
              if (_documents.isEmpty)
                SadeedBanner.error(
                  message: s.t(
                    'يرجى استيراد ملف PDF في مكتبتي أولاً لتتمكن من إنشاء اختبار.',
                    'Import a PDF in your Library first to generate a quiz.',
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  decoration: InputDecoration(
                    labelText: s.t('اختر المستند الدراسي', 'Select study document'),
                    isDense: true,
                    fillColor: SadeedColors.purePaper,
                  ),
                  items: _documents
                      .map(
                        (d) => DropdownMenuItem(
                          value: d.id,
                          child: Text(
                            ArabicTextNormalizer.fix(d.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _generateQuiz(val);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        SadeedSectionHeader(
          title: s.t('الاختبارات السابقة', 'Previous Quizzes'),
        ),
        const SizedBox(height: 10),
        if (_quizzes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: SadeedEmptyState(
              icon: Icons.quiz_outlined,
              title: s.t('لا توجد اختبارات سابقة بعد', 'No quizzes yet'),
              subtitle: s.t(
                'اختر أحد مستنداتك بالأعلى لإنشاء اختبارك الأول.',
                'Select a document above to create your first quiz.',
              ),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: SadeedColors.purePaper,
              borderRadius: BorderRadius.circular(SadeedRadii.lg),
              border: Border.all(color: SadeedColors.hairlineBorder),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _quizzes.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, idx) {
                final q = _quizzes[idx];
                final isCompleted = q.status == 'completed';
                return ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? SadeedColors.successTint
                          : SadeedColors.softSage,
                      borderRadius: BorderRadius.circular(SadeedRadii.sm),
                    ),
                    child: Icon(
                      isCompleted
                          ? Icons.check_circle_outline_rounded
                          : Icons.quiz_outlined,
                      size: 19,
                      color: isCompleted
                          ? SadeedColors.successGreen
                          : SadeedColors.deepForestGreen,
                    ),
                  ),
                  title: Text(
                    ArabicTextNormalizer.fix(q.title),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                  subtitle: Text(
                    '${q.questionCount} ${s.t("أسئلة", "questions")} • ${isCompleted ? s.t("مكتمل", "Completed") : s.t("جاهز", "Ready")}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: SadeedColors.charcoalTertiary,
                    ),
                  ),
                  trailing: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () {
                      setState(() {
                        _activeQuiz = q;
                        _userAnswers.clear();
                        _lastAttempt = null;
                      });
                    },
                    child: Text(s.t('بدء الحل', 'Start')),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildActiveQuizView(SadeedStrings s) {
    final quiz = _activeQuiz!;
    final attempt = _lastAttempt;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ArabicTextNormalizer.fix(quiz.title),
                  style: const TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: SadeedColors.charcoal,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _activeQuiz = null),
              ),
            ],
          ),
          if (attempt != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: attempt.score >= 70
                    ? SadeedColors.successTint
                    : SadeedColors.warningTint,
                borderRadius: BorderRadius.circular(SadeedRadii.lg),
                border: Border.all(
                  color: attempt.score >= 70
                      ? SadeedColors.sageBorder
                      : SadeedColors.goldBorder,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '${s.t("النتيجة النهائية", "Final Score")}: ${attempt.score.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: attempt.score >= 70
                          ? SadeedColors.successGreen
                          : SadeedColors.warningAmber,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.t(
                      'أجبت بشكل صحيح عن ${attempt.correctAnswers} من إجمالي ${attempt.totalQuestions} أسئلة.',
                      'You answered ${attempt.correctAnswers} of ${attempt.totalQuestions} questions correctly.',
                    ),
                    style: const TextStyle(
                      fontSize: 13,
                      color: SadeedColors.charcoalSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          ...quiz.questions.map((q) => _buildQuizQuestionItem(q, s)),
          const SizedBox(height: 16),
          if (attempt == null)
            FilledButton.icon(
              onPressed: _userAnswers.length < quiz.questions.length
                  ? null
                  : _submitActiveQuiz,
              icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
              label: Text(
                s.t('تصحيح الإجابات وحفظ النتيجة', 'Submit & Grade'),
              ),
            )
          else
            OutlinedButton(
              onPressed: () => setState(() => _activeQuiz = null),
              child: Text(s.t('العودة لقائمة الاختبارات', 'Back to Quizzes')),
            ),
        ],
      ),
    );
  }

  Widget _buildQuizQuestionItem(QuizQuestionEntity q, SadeedStrings s) {
    final isSubmitted = _lastAttempt != null;
    final selected = _userAnswers[q.id];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: SadeedColors.softSage,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${q.questionOrder + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: SadeedColors.deepForestGreen,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ArabicTextNormalizer.fix(q.questionText),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    height: 1.5,
                    color: SadeedColors.charcoal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...q.options.map((opt) {
            final isChosen = selected == opt.optionText;
            Color tileColor = SadeedColors.warmIvory;
            Color borderColor = SadeedColors.hairlineBorder;
            if (isSubmitted) {
              if (opt.isCorrect) {
                tileColor = SadeedColors.successTint;
                borderColor = SadeedColors.sageBorder;
              } else if (isChosen && !opt.isCorrect) {
                tileColor = SadeedColors.errorTint;
                borderColor = const Color(0xFFE7CACA);
              }
            } else if (isChosen) {
              tileColor = SadeedColors.softSage;
              borderColor = SadeedColors.deepForestGreen;
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: tileColor,
                borderRadius: BorderRadius.circular(SadeedRadii.md),
                border: Border.all(color: borderColor),
              ),
              child: RadioListTile<String>(
                value: opt.optionText,
                groupValue: selected,
                activeColor: SadeedColors.deepForestGreen,
                title: Text(
                  ArabicTextNormalizer.fix(opt.optionText),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: SadeedColors.charcoal,
                  ),
                ),
                dense: true,
                onChanged: isSubmitted
                    ? null
                    : (val) {
                        if (val != null) setState(() => _userAnswers[q.id] = val);
                      },
              ),
            );
          }),
          if (isSubmitted) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SadeedColors.champagneGoldTint,
                borderRadius: BorderRadius.circular(SadeedRadii.sm),
                border: Border.all(color: SadeedColors.goldBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ArabicTextNormalizer.fix(q.explanation),
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${s.t("الصفحة المصدر: صفحة", "Source page:")} ${q.sourcePageNumber}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: SadeedColors.champagneGoldDark,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ================= Flashcards Tab =================
  Widget _buildFlashcardsTab(SadeedStrings s) {
    if (_flashcards.isEmpty) {
      return SadeedEmptyState(
        icon: Icons.style_outlined,
        title: s.t('لا توجد بطاقات تعليمية بعد', 'No flashcards yet'),
        subtitle: s.t(
          'اختر مستنداً من مكتبتك لتوليد بطاقات مراجعة متباعدة تلقائياً.',
          'Generate spaced-repetition flashcards directly from your library documents.',
        ),
        action: _documents.isNotEmpty
            ? FilledButton.icon(
                onPressed: () => _generateFlashcards(_documents.first.id),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(
                  s.t(
                    'توليد بطاقات من "${ArabicTextNormalizer.fix(_documents.first.title)}"',
                    'Generate from "${ArabicTextNormalizer.fix(_documents.first.title)}"',
                  ),
                ),
              )
            : null,
      );
    }

    final card = _flashcards[_currentCardIndex];

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SadeedStatusPill(
                label: s.t(
                  'بطاقة ${_currentCardIndex + 1} من ${_flashcards.length}',
                  'Card ${_currentCardIndex + 1} of ${_flashcards.length}',
                ),
              ),
              if (_documents.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(s.t('توليد المزيد', 'Generate more')),
                  onPressed: () => _generateFlashcards(_documents.first.id),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _isCardFlipped = !_isCardFlipped),
              borderRadius: BorderRadius.circular(SadeedRadii.xl),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: _isCardFlipped
                      ? SadeedColors.purePaper
                      : SadeedColors.deepForestGreen,
                  borderRadius: BorderRadius.circular(SadeedRadii.xl),
                  border: Border.all(
                    color: _isCardFlipped
                        ? SadeedColors.champagneGold
                        : SadeedColors.champagneGold.withValues(alpha: 0.4),
                    width: _isCardFlipped ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SadeedStatusPill(
                      label: _isCardFlipped
                          ? s.t('الإجابة والشرح', 'Answer & Explanation')
                          : s.t('السؤال والمفهوم', 'Question & Concept'),
                      backgroundColor: _isCardFlipped
                          ? SadeedColors.champagneGoldTint
                          : Colors.white.withValues(alpha: 0.12),
                      foregroundColor: _isCardFlipped
                          ? SadeedColors.champagneGoldDark
                          : const Color(0xFFF3E6CB),
                      borderColor: _isCardFlipped
                          ? SadeedColors.goldBorder
                          : SadeedColors.champagneGold.withValues(alpha: 0.4),
                    ),
                    const SizedBox(height: 26),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Text(
                          ArabicTextNormalizer.fix(
                            _isCardFlipped ? card.backText : card.frontText,
                          ),
                          style: TextStyle(
                            color: _isCardFlipped
                                ? SadeedColors.charcoal
                                : Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            height: 1.6,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.touch_app_outlined,
                          size: 15,
                          color: _isCardFlipped
                              ? SadeedColors.charcoalTertiary
                              : Colors.white70,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          s.t('اضغط على البطاقة لقلبها', 'Tap card to flip'),
                          style: TextStyle(
                            color: _isCardFlipped
                                ? SadeedColors.charcoalTertiary
                                : Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_isCardFlipped) ...[
            Text(
              s.t(
                'مدى تذكرك للمعلومة (التكرار المتباعد):',
                'How well did you recall this?',
              ),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: SadeedColors.charcoalSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _buildRatingButton(
                    1,
                    s.t('صعب جداً', 'Hard'),
                    SadeedColors.errorCrimson,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildRatingButton(
                    3,
                    s.t('متوسط', 'Good'),
                    SadeedColors.champagneGoldDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildRatingButton(
                    5,
                    s.t('ممتاز وسهل', 'Easy'),
                    SadeedColors.successGreen,
                  ),
                ),
              ],
            ),
          ] else
            Text(
              s.t(
                'اقرأ السؤال وحاول تذكره، ثم اقلب البطاقة للتقييم.',
                'Read the prompt, recall the answer, then flip to rate.',
              ),
              style: const TextStyle(
                color: SadeedColors.charcoalTertiary,
                fontSize: 12.5,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRatingButton(int rating, String label, Color color) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.65)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      ),
      onPressed: () => _rateCard(rating),
      child: Text(
        '$rating ★ $label',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  // ================= Daily Dose Tab =================
  Widget _buildDailyDoseTab(SadeedStrings s) {
    final session = _dailySession;
    if (session == null || session.questions.isEmpty) {
      return SadeedEmptyState(
        icon: Icons.bolt_rounded,
        title: s.t('لا توجد جرعة دراسية لليوم', 'No daily dose available'),
        subtitle: s.t(
          'أضف مستندات إلى مكتبتك لتوليد جرعة مراجعة يومية مخصصة.',
          'Add documents to your library to generate today\'s study dose.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: SadeedColors.champagneGoldTint,
            borderRadius: BorderRadius.circular(SadeedRadii.md),
            border: Border.all(color: SadeedColors.goldBorder),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.bolt_rounded,
                color: SadeedColors.champagneGoldDark,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.t(
                    'جلسة اليوم (${session.sessionDate}) — تهدف لتثبيت المعلومات ومراجعة المفاهيم السابقة.',
                    'Today\'s session (${session.sessionDate}) — designed to reinforce key concepts.',
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: SadeedColors.charcoal,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...session.questions.map((q) {
          final chosenOption = _dailyUserAnswers[q.id];
          final isAnswered = chosenOption != null;
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: SadeedColors.purePaper,
              borderRadius: BorderRadius.circular(SadeedRadii.lg),
              border: Border.all(color: SadeedColors.hairlineBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.t("سؤال", "Question")} ${q.questionOrder + 1}: ${ArabicTextNormalizer.fix(q.questionText)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    height: 1.5,
                    color: SadeedColors.charcoal,
                  ),
                ),
                const SizedBox(height: 10),
                ...q.options.map((opt) {
                  final isSelected = chosenOption == opt;
                  final isRightOption =
                      opt.trim() == q.correctAnswer.trim();
                  Color tileColor = SadeedColors.warmIvory;
                  Color borderColor = SadeedColors.hairlineBorder;
                  IconData icon = Icons.circle_outlined;
                  Color iconColor = SadeedColors.charcoalTertiary;

                  if (isAnswered) {
                    if (isRightOption) {
                      tileColor = SadeedColors.successTint;
                      borderColor = SadeedColors.sageBorder;
                      icon = Icons.check_circle_rounded;
                      iconColor = SadeedColors.successGreen;
                    } else if (isSelected && !isRightOption) {
                      tileColor = SadeedColors.errorTint;
                      borderColor = const Color(0xFFE7CACA);
                      icon = Icons.cancel_rounded;
                      iconColor = SadeedColors.errorCrimson;
                    }
                  }

                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: tileColor,
                      borderRadius: BorderRadius.circular(SadeedRadii.md),
                      border: Border.all(color: borderColor),
                    ),
                    child: ListTile(
                      title: Text(
                        ArabicTextNormalizer.fix(opt),
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: SadeedColors.charcoal,
                        ),
                      ),
                      leading: Icon(icon, size: 19, color: iconColor),
                      dense: true,
                      onTap: isAnswered
                          ? null
                          : () async {
                              setState(() {
                                _dailyUserAnswers[q.id] = opt;
                              });
                              await _studyService.completeDailyDoseQuestion(
                                sessionId: session.id,
                                questionId: q.id,
                                userAnswer: opt,
                              );
                              await _loadAllStudyData();
                            },
                    ),
                  );
                }),
                if (isAnswered) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SadeedColors.softSage,
                      borderRadius: BorderRadius.circular(SadeedRadii.sm),
                    ),
                    child: Text(
                      '${s.t("التفسير والمصدر:", "Explanation & source:")} ${ArabicTextNormalizer.fix(q.explanation)} (${s.t("صفحة", "p.")} ${q.sourcePageNumber})',
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: SadeedColors.deepForestDark,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }
}
