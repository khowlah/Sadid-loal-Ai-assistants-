import 'package:flutter/material.dart';
import '../theme/sadeed_theme.dart';
import 'sadeed_logo.dart';

/// Editorial section heading with optional trailing action.
class SadeedSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SadeedSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: SadeedColors.charcoal,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: SadeedColors.charcoalTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Subtle rounded status pill with restrained semantic colors.
class SadeedStatusPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;

  const SadeedStatusPill({
    super.key,
    required this.label,
    this.icon,
    this.backgroundColor = SadeedColors.softSage,
    this.foregroundColor = SadeedColors.deepForestGreen,
    this.borderColor,
  });

  factory SadeedStatusPill.gold({
    required String label,
    IconData? icon,
  }) =>
      SadeedStatusPill(
        label: label,
        icon: icon,
        backgroundColor: SadeedColors.champagneGoldTint,
        foregroundColor: SadeedColors.champagneGoldDark,
        borderColor: SadeedColors.goldBorder,
      );

  factory SadeedStatusPill.success({
    required String label,
    IconData? icon,
  }) =>
      SadeedStatusPill(
        label: label,
        icon: icon,
        backgroundColor: SadeedColors.successTint,
        foregroundColor: SadeedColors.successGreen,
        borderColor: SadeedColors.sageBorder,
      );

  factory SadeedStatusPill.warning({
    required String label,
    IconData? icon,
  }) =>
      SadeedStatusPill(
        label: label,
        icon: icon,
        backgroundColor: SadeedColors.warningTint,
        foregroundColor: SadeedColors.warningAmber,
        borderColor: SadeedColors.goldBorder,
      );

  factory SadeedStatusPill.error({
    required String label,
    IconData? icon,
  }) =>
      SadeedStatusPill(
        label: label,
        icon: icon,
        backgroundColor: SadeedColors.errorTint,
        foregroundColor: SadeedColors.errorCrimson,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(SadeedRadii.pill),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foregroundColor),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: foregroundColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Serene centered empty state used consistently across screens.
class SadeedEmptyState extends StatelessWidget {
  final IconData? icon;
  final bool showLogo;
  final String title;
  final String subtitle;
  final Widget? action;

  const SadeedEmptyState({
    super.key,
    this.icon,
    this.showLogo = false,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SadeedSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showLogo)
                const SadeedLogo(size: 76)
              else
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: SadeedColors.softSage,
                    borderRadius: BorderRadius.circular(SadeedRadii.lg),
                    border: Border.all(color: SadeedColors.sageBorder),
                  ),
                  child: Icon(
                    icon ?? Icons.auto_stories_outlined,
                    size: 30,
                    color: SadeedColors.deepForestGreen,
                  ),
                ),
              const SizedBox(height: SadeedSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: SadeedColors.charcoal,
                ),
              ),
              const SizedBox(height: SadeedSpacing.xs),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.6,
                  color: SadeedColors.charcoalSecondary,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: SadeedSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm loading view with optional status message.
class SadeedLoadingState extends StatelessWidget {
  final String message;

  const SadeedLoadingState({
    super.key,
    this.message = 'جارٍ التحضير...',
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SadeedSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: SadeedColors.deepForestGreen,
              ),
            ),
            const SizedBox(height: SadeedSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                color: SadeedColors.charcoalSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Restrained inline banner for errors or live processing status.
class SadeedBanner extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
  final Widget? trailing;

  const SadeedBanner({
    super.key,
    required this.message,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
    this.trailing,
  });

  factory SadeedBanner.error({
    required String message,
    Widget? trailing,
  }) =>
      SadeedBanner(
        message: message,
        icon: Icons.error_outline_rounded,
        backgroundColor: SadeedColors.errorTint,
        foregroundColor: SadeedColors.errorCrimson,
        borderColor: const Color(0xFFE7CACA),
        trailing: trailing,
      );

  factory SadeedBanner.info({
    required String message,
    IconData icon = Icons.info_outline_rounded,
    Widget? trailing,
  }) =>
      SadeedBanner(
        message: message,
        icon: icon,
        backgroundColor: SadeedColors.softSage,
        foregroundColor: SadeedColors.deepForestGreen,
        borderColor: SadeedColors.sageBorder,
        trailing: trailing,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(SadeedRadii.md),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 17, color: foregroundColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: foregroundColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}
