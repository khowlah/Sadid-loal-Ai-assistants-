import 'package:flutter/material.dart';
import '../theme/sadeed_theme.dart';

/// Displays the official Sadeed logo cleanly without distorting or modifying
/// the original artwork. Uses a gentle outer clip to trim only the outer
/// dark margin of the rounded-square asset so it sits naturally on Warm Ivory.
class SadeedLogo extends StatelessWidget {
  final double size;
  final double? borderRadius;
  final bool showBorder;

  const SadeedLogo({
    super.key,
    this.size = 48,
    this.borderRadius,
    this.showBorder = true,
  });

  static const String assetPath = 'assets/branding/sadeed_logo.jpg';

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? (size * 0.22);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: showBorder
            ? Border.all(
                color: SadeedColors.goldBorder.withValues(alpha: 0.7),
                width: 1,
              )
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius > 1 ? radius - 1 : radius),
        child: Transform.scale(
          scale: 1.06,
          child: Image.asset(
            assetPath,
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => Container(
              color: SadeedColors.warmIvory,
              alignment: Alignment.center,
              child: Icon(
                Icons.auto_stories_rounded,
                size: size * 0.55,
                color: SadeedColors.deepForestGreen,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
