import 'package:flutter/material.dart';
import '../../data/repositories/achievement_repository.dart';
import '../../data/repositories/document_repository.dart';
import '../../domain/entities/study_entity.dart';
import '../../domain/services/study_service.dart';
import '../settings/settings_sheet.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_logo.dart';
import '../shared/widgets/sadeed_ui_components.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onNavigateToLibrary;
  final VoidCallback onNavigateToAssistant;
  final VoidCallback onNavigateToStudy;
  final VoidCallback onNavigateToStickers;
  final Locale currentLocale;
  final ValueChanged<Locale>? onLocaleChanged;

  const HomeScreen({
    super.key,
    required this.onNavigateToLibrary,
    required this.onNavigateToAssistant,
    required this.onNavigateToStudy,
    required this.onNavigateToStickers,
    this.currentLocale = const Locale('ar'),
    this.onLocaleChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final StudyService _studyService = StudyService();
  final DocumentRepository _docRepo = DocumentRepository();
  final AchievementRepository _achievementRepo = AchievementRepository();

  DailyStudySessionEntity? _dailySession;
  int _docCount = 0;
  int _dueCardsCount = 0;
  int _earnedStickersCount = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final session = await _studyService.getOrGenerateDailyDose();
      final docs = await _docRepo.getAllDocuments();
      final dueCards = await _studyService.getDueFlashcards();
      final stickers = await _achievementRepo.getAllStickers();

      if (!mounted) return;
      setState(() {
        _dailySession = session;
        _docCount = docs.length;
        _dueCardsCount = dueCards.length;
        _earnedStickersCount = stickers.where((s) => s.isEarned).length;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const SadeedLogo(size: 34, borderRadius: 9),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.brandShort,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: SadeedColors.deepForestGreen,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    s.brandSubtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: SadeedColors.charcoalTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: s.refresh,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: _loadDashboardData,
          ),
          IconButton(
            tooltip: s.settings,
            icon: const Icon(Icons.tune_rounded, size: 21),
            onPressed: () => SettingsSheet.show(
              context,
              currentLocale: widget.currentLocale,
              onLocaleChanged: widget.onLocaleChanged,
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: SadeedColors.hairlineBorder),
        ),
      ),
      body: _isLoading
          ? SadeedLoadingState(
              message: s.t('جارٍ تجهيز ملخصك الدراسي...', 'Preparing your study overview...'),
            )
          : RefreshIndicator(
              color: SadeedColors.deepForestGreen,
              backgroundColor: SadeedColors.purePaper,
              onRefresh: _loadDashboardData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                children: [
                  _buildEditorialWelcomeBanner(s),
                  const SizedBox(height: 16),
                  _buildUnifiedMetricsStrip(s),
                  const SizedBox(height: 18),
                  _buildDailyDoseSection(s),
                  const SizedBox(height: 24),
                  SadeedSectionHeader(
                    title: s.t('الوصول السريع', 'Quick Access'),
                    subtitle: s.t(
                      'ابدأ جلسة القراءة أو المراجعة مباشرة',
                      'Jump straight into reading or active recall',
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildQuickActionsGroup(s),
                ],
              ),
            ),
    );
  }

  Widget _buildEditorialWelcomeBanner(SadeedStrings s) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: SadeedColors.deepForestGreen,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(
          color: SadeedColors.champagneGold.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  border: Border.all(
                    color: SadeedColors.champagneGold.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.offline_bolt_rounded,
                      size: 13,
                      color: SadeedColors.champagneGold,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      s.offlineBadge,
                      style: const TextStyle(
                        color: Color(0xFFF3E6CB),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: SadeedColors.champagneGold,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            s.t('أهلاً بك في مساحة دراستك', 'Welcome to your study space'),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            s.t(
              'سديد يحول ملفاتك ومذكراتك إلى تجربة دراسة هادئة وتفاعلية بالكامل على جهازك.',
              'Sadeed turns your textbooks and notes into a calm, interactive offline study workspace.',
            ),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 13.5,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnifiedMetricsStrip(SadeedStrings s) {
    return Container(
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _MetricCell(
                icon: Icons.description_outlined,
                value: '$_docCount',
                unit: s.t('ملف', 'PDFs'),
                label: s.navLibrary,
                accentColor: SadeedColors.deepForestGreen,
                onTap: widget.onNavigateToLibrary,
              ),
            ),
            const VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 14,
              endIndent: 14,
              color: SadeedColors.hairlineBorder,
            ),
            Expanded(
              child: _MetricCell(
                icon: Icons.style_outlined,
                value: '$_dueCardsCount',
                unit: s.t('بطاقة', 'Due'),
                label: s.t('بطاقات مستحقة', 'Flashcards'),
                accentColor: SadeedColors.deepForestSoft,
                onTap: widget.onNavigateToStudy,
              ),
            ),
            const VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 14,
              endIndent: 14,
              color: SadeedColors.hairlineBorder,
            ),
            Expanded(
              child: _MetricCell(
                icon: Icons.military_tech_outlined,
                value: '$_earnedStickersCount',
                unit: s.t('ملصق', 'Earned'),
                label: s.t('ملصقاتي', 'Badges'),
                accentColor: SadeedColors.champagneGoldDark,
                onTap: widget.onNavigateToStickers,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyDoseSection(SadeedStrings s) {
    final session = _dailySession;
    final isDone = session?.status == 'completed';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: SadeedColors.champagneGoldTint,
                  borderRadius: BorderRadius.circular(SadeedRadii.sm),
                  border: Border.all(color: SadeedColors.goldBorder),
                ),
                child: const Icon(
                  Icons.bolt_rounded,
                  color: SadeedColors.champagneGoldDark,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.t('الجرعة الدراسية اليومية', 'Daily Study Dose'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: SadeedColors.charcoal,
                  ),
                ),
              ),
              if (isDone)
                SadeedStatusPill.success(
                  label: s.t('مكتملة اليوم', 'Completed'),
                  icon: Icons.check_circle_outline_rounded,
                )
              else
                SadeedStatusPill.gold(
                  label: s.t('3 أسئلة سريعة', '3 Quick Questions'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isDone
                ? s.t(
                    'رائع! أكملت جرعتك اليومية وأجبت عن ${session?.correctAnswers ?? 0} من ${session?.totalQuestions ?? 3} أسئلة بشكل صحيح.',
                    'Well done! You completed today\'s dose with ${session?.correctAnswers ?? 0} of ${session?.totalQuestions ?? 3} correct answers.',
                  )
                : s.t(
                    'ثلاثة أسئلة مختارة من ملفاتك لتنشيط ذاكرتك وتثبيت المفاهيم الأساسية.',
                    'Three focused questions from your materials to reinforce key concepts.',
                  ),
            style: const TextStyle(
              color: SadeedColors.charcoalSecondary,
              fontSize: 13.5,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: widget.onNavigateToStudy,
              icon: Icon(
                isDone ? Icons.replay_rounded : Icons.play_arrow_rounded,
                size: 20,
              ),
              label: Text(
                isDone
                    ? s.t('مراجعة الأسئلة', 'Review Questions')
                    : s.t('ابدأ الجرعة اليومية الآن', 'Start Daily Dose'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsGroup(SadeedStrings s) {
    return Container(
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: Column(
        children: [
          _QuickActionRow(
            icon: Icons.chat_bubble_outline_rounded,
            title: s.t('اسأل ملفاتك الدراسية', 'Ask Your Study Files'),
            subtitle: s.t(
              'احصل على إجابات موثقة بالمصادر وأرقام الصفحات',
              'Get answers grounded with page citations',
            ),
            onTap: widget.onNavigateToAssistant,
          ),
          const Divider(height: 1, indent: 64, endIndent: 16),
          _QuickActionRow(
            icon: Icons.quiz_outlined,
            title: s.t('اختبر نفسك وراجع بذكاء', 'Quizzes & Spaced Repetition'),
            subtitle: s.t(
              'توليد اختبارات ذكية ومراجعة متباعدة للبطاقات',
              'Smart quizzes and spaced flashcard review',
            ),
            onTap: widget.onNavigateToStudy,
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final IconData icon;
  final String value;
  final String unit;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  const _MetricCell({
    required this.icon,
    required this.value,
    required this.unit,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SadeedRadii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accentColor, size: 21),
            const SizedBox(height: 8),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                children: [
                  TextSpan(
                    text: '$value ',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                  TextSpan(
                    text: unit,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accentColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                color: SadeedColors.charcoalTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SadeedRadii.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: SadeedColors.softSage,
                borderRadius: BorderRadius.circular(SadeedRadii.md),
                border: Border.all(color: SadeedColors.sageBorder),
              ),
              child: Icon(icon, size: 20, color: SadeedColors.deepForestGreen),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: SadeedColors.charcoalSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 15,
              color: SadeedColors.charcoalTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
