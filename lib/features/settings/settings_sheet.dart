import 'package:flutter/material.dart';
import '../../ai/llm/local_llm_service.dart';
import '../assistant/model_manager_sheet.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_logo.dart';
import '../shared/widgets/sadeed_ui_components.dart';

/// Presentation-only Application Settings sheet:
/// Language (Arabic RTL / English LTR), quick link to AI Model Manager,
/// and Sadeed offline identity details.
class SettingsSheet extends StatelessWidget {
  final Locale currentLocale;
  final ValueChanged<Locale>? onLocaleChanged;
  final VoidCallback? onModelStatusChanged;

  const SettingsSheet({
    super.key,
    required this.currentLocale,
    this.onLocaleChanged,
    this.onModelStatusChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required Locale currentLocale,
    ValueChanged<Locale>? onLocaleChanged,
    VoidCallback? onModelStatusChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SettingsSheet(
        currentLocale: currentLocale,
        onLocaleChanged: onLocaleChanged,
        onModelStatusChanged: onModelStatusChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final isAr = currentLocale.languageCode == 'ar';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: SadeedColors.hairlineBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header with official logo
            Row(
              children: [
                const SadeedLogo(size: 46, borderRadius: 12),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.t('إعدادات سديد', 'Sadeed Settings'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: SadeedColors.charcoal,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.brandSubtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: SadeedColors.charcoalSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SadeedStatusPill.success(
                  label: s.t('محلي 100%', '100% Local'),
                  icon: Icons.shield_outlined,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Language Preference Section
            Text(
              s.t('لغة الواجهة والاتجاه', 'Interface Language & Direction'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: SadeedColors.charcoalSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: SadeedColors.recessedIvory,
                borderRadius: BorderRadius.circular(SadeedRadii.md),
                border: Border.all(color: SadeedColors.hairlineBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _LocaleOptionTile(
                      label: 'العربية (RTL)',
                      selected: isAr,
                      onTap: () {
                        onLocaleChanged?.call(const Locale('ar'));
                        Navigator.pop(context);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _LocaleOptionTile(
                      label: 'English (LTR)',
                      selected: !isAr,
                      onTap: () {
                        onLocaleChanged?.call(const Locale('en'));
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // AI Models Manager entry
            InkWell(
              onTap: () {
                Navigator.pop(context);
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ModelManagerSheet(
                    llmService: LocalLLMService(),
                    onStatusChanged: onModelStatusChanged ?? () {},
                  ),
                );
              },
              borderRadius: BorderRadius.circular(SadeedRadii.md),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: SadeedColors.purePaper,
                  borderRadius: BorderRadius.circular(SadeedRadii.md),
                  border: Border.all(color: SadeedColors.hairlineBorder),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: SadeedColors.softSage,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.memory_rounded,
                        size: 20,
                        color: SadeedColors.deepForestGreen,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.t('إدارة النماذج المحلية', 'Local AI Models'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: SadeedColors.charcoal,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.t(
                              'تنزيل وتفعيل نماذج Qwen و Gemma و محرك E5',
                              'Download & switch Qwen, Gemma & E5 embeddings',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: SadeedColors.charcoalSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: SadeedColors.charcoalTertiary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Offline & Privacy Note
            SadeedBanner.info(
              icon: Icons.lock_outline_rounded,
              message: s.t(
                'جميع ملفاتك الدراسية ومحادثاتك محفوظة محلياً على جهازك ولا تُرسل إلى أي خادم خارجي.',
                'All study PDFs, embeddings, and chats stay strictly on your device with zero cloud tracking.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocaleOptionTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LocaleOptionTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SadeedRadii.sm),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? SadeedColors.deepForestGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(SadeedRadii.sm),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : SadeedColors.charcoalSecondary,
          ),
        ),
      ),
    );
  }
}
