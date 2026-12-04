import 'package:flutter/material.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'assistant/assistant_screen.dart';
import 'smart_study/smart_study_screen.dart';
import 'achievements/achievements_screen.dart';
import 'shared/localization/app_strings.dart';
import 'shared/theme/sadeed_theme.dart';

class MainNavigationScreen extends StatefulWidget {
  final Locale currentLocale;
  final ValueChanged<Locale>? onLocaleChanged;

  const MainNavigationScreen({
    super.key,
    this.currentLocale = const Locale('ar'),
    this.onLocaleChanged,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  void _navigateToIndex(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final screens = [
      HomeScreen(
        onNavigateToLibrary: () => _navigateToIndex(1),
        onNavigateToAssistant: () => _navigateToIndex(2),
        onNavigateToStudy: () => _navigateToIndex(3),
        onNavigateToStickers: () => _navigateToIndex(4),
        currentLocale: widget.currentLocale,
        onLocaleChanged: widget.onLocaleChanged,
      ),
      const LibraryScreen(),
      AssistantScreen(
        currentLocale: widget.currentLocale,
        onLocaleChanged: widget.onLocaleChanged,
      ),
      const SmartStudyScreen(),
      const AchievementsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: SadeedColors.purePaper,
          border: Border(
            top: BorderSide(color: SadeedColors.hairlineBorder, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _navigateToIndex,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home_rounded),
              label: s.navHome,
            ),
            NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: const Icon(Icons.folder_rounded),
              label: s.navLibrary,
            ),
            NavigationDestination(
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: const Icon(Icons.chat_bubble_rounded),
              label: s.navAssistant,
            ),
            NavigationDestination(
              icon: const Icon(Icons.quiz_outlined),
              selectedIcon: const Icon(Icons.quiz_rounded),
              label: s.navStudy,
            ),
            NavigationDestination(
              icon: const Icon(Icons.emoji_events_outlined),
              selectedIcon: const Icon(Icons.emoji_events_rounded),
              label: s.navAchievements,
            ),
          ],
        ),
      ),
    );
  }
}
