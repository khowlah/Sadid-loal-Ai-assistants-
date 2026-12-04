import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'features/main_navigation_screen.dart';
import 'features/shared/theme/sadeed_theme.dart';
import 'features/splash/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SadidApp());
}

class SadidApp extends StatefulWidget {
  const SadidApp({super.key});

  @override
  State<SadidApp> createState() => _SadidAppState();
}

class _SadidAppState extends State<SadidApp> {
  // الافتراضي هو اللغة العربية
  Locale _locale = const Locale('ar');

  void _setLocale(Locale newLocale) {
    if (_locale == newLocale) return;
    setState(() => _locale = newLocale);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'سديد — رفيق دراستك الشخصي',
      locale: _locale,
      supportedLocales: const [
        Locale('ar'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: SadeedTheme.lightTheme(),
      home: SplashOverlayShell(
        child: MainNavigationScreen(
          currentLocale: _locale,
          onLocaleChanged: _setLocale,
        ),
      ),
    );
  }
}
