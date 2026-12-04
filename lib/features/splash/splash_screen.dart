import 'package:flutter/material.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_logo.dart';

/// Brief, serene launch splash showcasing the official Sadeed identity
/// before revealing the main application shell.
/// Uses an AnimationController (rather than a raw Timer) so animations
/// complete cleanly in both real runs and widget tests.
class SplashOverlayShell extends StatefulWidget {
  final Widget child;

  const SplashOverlayShell({super.key, required this.child});

  @override
  State<SplashOverlayShell> createState() => _SplashOverlayShellState();
}

class _SplashOverlayShellState extends State<SplashOverlayShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoScale;
  late final Animation<double> _contentFade;
  late final Animation<double> _overlayFade;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );

    _logoScale = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.5, curve: Curves.easeOutCubic),
      ),
    );
    _contentFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
      ),
    );
    _overlayFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.72, 1.0, curve: Curves.easeInOut),
      ),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _dismissed = true);
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return widget.child;

    final s = SadeedStrings.of(context);
    return Stack(
      children: [
        widget.child,
        FadeTransition(
          opacity: _overlayFade,
          child: Scaffold(
            backgroundColor: SadeedColors.warmIvory,
            body: Center(
              child: FadeTransition(
                opacity: _contentFade,
                child: ScaleTransition(
                  scale: _logoScale,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SadeedLogo(size: 112, borderRadius: 26),
                      const SizedBox(height: SadeedSpacing.lg),
                      Text(
                        s.brandShort,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: SadeedColors.deepForestGreen,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.brandSubtitle,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: SadeedColors.charcoalSecondary,
                        ),
                      ),
                      const SizedBox(height: SadeedSpacing.lg),
                      Container(
                        width: 44,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: SadeedColors.champagneGold,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
