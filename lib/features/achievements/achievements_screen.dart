import 'package:flutter/material.dart';
import '../../data/repositories/achievement_repository.dart';
import '../../domain/entities/achievement_entity.dart';
import '../../domain/services/achievement_service.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_ui_components.dart';

class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  final AchievementService _achievementService = AchievementService();
  final AchievementRepository _repo = AchievementRepository();

  List<StickerEntity> _stickers = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadStickers();
  }

  Future<void> _loadStickers() async {
    setState(() => _isLoading = true);
    try {
      await _achievementService.checkAndAwardAchievements();
      final list = await _repo.getAllStickers();
      if (mounted) {
        setState(() {
          _stickers = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showStickerDetails(StickerEntity sticker) {
    final s = SadeedStrings.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: sticker.isEarned
                    ? SadeedColors.champagneGoldTint
                    : SadeedColors.recessedIvory,
                shape: BoxShape.circle,
                border: Border.all(
                  color: sticker.isEarned
                      ? SadeedColors.goldBorder
                      : SadeedColors.hairlineBorder,
                ),
              ),
              child: Icon(
                sticker.isEarned
                    ? Icons.military_tech_rounded
                    : Icons.lock_outline_rounded,
                size: 22,
                color: sticker.isEarned
                    ? SadeedColors.champagneGoldDark
                    : SadeedColors.charcoalTertiary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                sticker.name,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sticker.description,
              style: const TextStyle(
                fontSize: 14,
                height: 1.55,
                color: SadeedColors.charcoalSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (sticker.isEarned)
              SadeedBanner.info(
                icon: Icons.check_circle_outline_rounded,
                message: s.t(
                  'تم الحصول عليه في: ${sticker.earnedAt != null ? sticker.earnedAt!.toLocal().toString().substring(0, 10) : "سابقاً"}',
                  'Earned on: ${sticker.earnedAt != null ? sticker.earnedAt!.toLocal().toString().substring(0, 10) : "Previously"}',
                ),
              )
            else
              SadeedBanner(
                icon: Icons.info_outline_rounded,
                message: s.t(
                  'هذا الإنجاز مقفل حالياً. استمر بالدراسة للحصول عليه!',
                  'This achievement is locked. Keep studying to unlock it!',
                ),
                backgroundColor: SadeedColors.recessedIvory,
                foregroundColor: SadeedColors.charcoalSecondary,
                borderColor: SadeedColors.hairlineBorder,
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.ok),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final earnedCount = _stickers.where((st) => st.isEarned).length;
    final total = _stickers.length;
    final progress = total > 0 ? earnedCount / total : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('دفتر الإنجازات والملصقات', 'Achievements')),
        actions: [
          IconButton(
            tooltip: s.refresh,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: _loadStickers,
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
              message: s.t('جارٍ تحميل إنجازاتك...', 'Loading achievements...'),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
              children: [
                // Editorial Progress Banner
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: SadeedColors.deepForestGreen,
                    borderRadius: BorderRadius.circular(SadeedRadii.lg),
                    border: Border.all(
                      color: SadeedColors.champagneGold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: SadeedColors.champagneGold
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: const Icon(
                              Icons.emoji_events_rounded,
                              color: SadeedColors.champagneGold,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.t(
                                    'دفتر إنجازاتك الدراسية',
                                    'Your Study Milestones',
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  s.t(
                                    'جمعت $earnedCount من أصل $total ملصق',
                                    '$earnedCount of $total badges earned',
                                  ),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: Colors.white.withValues(alpha: 0.15),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            SadeedColors.champagneGold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                SadeedSectionHeader(
                  title: s.t('شبكة الملصقات', 'Badge Collection'),
                  subtitle: s.t(
                    'اضغط على أي ملصق لعرض تفاصيله',
                    'Tap any badge to view details',
                  ),
                ),
                const SizedBox(height: 12),

                if (_stickers.isEmpty)
                  SadeedEmptyState(
                    icon: Icons.emoji_events_outlined,
                    title: s.t('لا توجد ملصقات حالياً', 'No badges yet'),
                    subtitle: s.t(
                      'ابدأ الدراسة وإضافة الملفات لفتح إنجازاتك.',
                      'Start studying and adding documents to unlock badges.',
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.96,
                    ),
                    itemCount: _stickers.length,
                    itemBuilder: (ctx, idx) =>
                        _buildStickerTile(_stickers[idx], s),
                  ),
              ],
            ),
    );
  }

  Widget _buildStickerTile(StickerEntity sticker, SadeedStrings s) {
    final isEarned = sticker.isEarned;

    return InkWell(
      onTap: () => _showStickerDetails(sticker),
      borderRadius: BorderRadius.circular(SadeedRadii.lg),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color:
              isEarned ? SadeedColors.purePaper : SadeedColors.recessedIvory,
          borderRadius: BorderRadius.circular(SadeedRadii.lg),
          border: Border.all(
            color: isEarned
                ? SadeedColors.goldBorder
                : SadeedColors.hairlineBorder,
            width: isEarned ? 1.4 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: isEarned
                    ? SadeedColors.champagneGoldTint
                    : SadeedColors.warmIvory,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isEarned
                      ? SadeedColors.champagneGold
                      : SadeedColors.hairlineBorder,
                ),
              ),
              child: Icon(
                isEarned
                    ? Icons.military_tech_rounded
                    : Icons.lock_outline_rounded,
                color: isEarned
                    ? SadeedColors.champagneGoldDark
                    : SadeedColors.charcoalTertiary,
                size: 28,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              sticker.name,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: isEarned
                    ? SadeedColors.charcoal
                    : SadeedColors.charcoalSecondary,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            isEarned
                ? SadeedStatusPill.gold(label: s.t('مكتسب', 'Earned'))
                : Text(
                    s.t('مقفل', 'Locked'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: SadeedColors.charcoalTertiary,
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}
