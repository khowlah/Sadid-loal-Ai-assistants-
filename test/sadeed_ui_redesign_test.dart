import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rag_pdf_app/features/assistant/assistant_screen.dart';
import 'package:rag_pdf_app/features/settings/settings_sheet.dart';
import 'package:rag_pdf_app/features/shared/theme/sadeed_theme.dart';
import 'package:rag_pdf_app/features/shared/widgets/sadeed_logo.dart';
import 'package:rag_pdf_app/features/shared/widgets/sadeed_markdown_view.dart';
import 'package:rag_pdf_app/main.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('sadeed_ui_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => tempDir.path,
    );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore Windows SQLite lock on temp dir at process teardown
    }
  });

  Future<void> pumpPastSplash(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> drainSqfliteTimers(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 11));
  }

  testWidgets('SadidApp shows splash then MainNavigationScreen in Arabic RTL',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SadidApp());
    await pumpPastSplash(tester);

    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('مكتبتي'), findsOneWidget);
    expect(find.text('المساعد'), findsOneWidget);
    expect(find.text('اختبر نفسك'), findsOneWidget);
    expect(find.text('الإنجازات'), findsOneWidget);

    await tester.tap(find.text('مكتبتي'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مكتبتي الدراسية'), findsOneWidget);

    await tester.tap(find.text('المساعد'));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('اختبر نفسك'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('اختبر نفسك وراجع بذكاء'), findsOneWidget);

    await tester.tap(find.text('الإنجازات'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('دفتر الإنجازات والملصقات'), findsOneWidget);

    await drainSqfliteTimers(tester);
  });

  testWidgets(
      'SadidApp switches smoothly from Arabic RTL to English LTR via Settings',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SadidApp());
    await pumpPastSplash(tester);

    // Open Settings sheet from Home AppBar
    await tester.tap(find.byIcon(Icons.tune_rounded).first);
    await tester.pump(const Duration(milliseconds: 400));

    final englishOption = find.text('English (LTR)');
    expect(englishOption, findsOneWidget);
    await tester.ensureVisible(englishOption);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(englishOption);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Assistant'), findsOneWidget);
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('Achievements'), findsOneWidget);

    await drainSqfliteTimers(tester);
  });

  testWidgets('AssistantScreen drawer and New Conversation render cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SadidApp());
    await pumpPastSplash(tester);

    await tester.tap(find.text('المساعد'));
    await tester.pump(const Duration(milliseconds: 350));

    // Open history drawer on AssistantScreen's Scaffold
    final assistantScaffold = tester.firstState<ScaffoldState>(
      find.descendant(
        of: find.byType(AssistantScreen),
        matching: find.byType(Scaffold),
      ),
    );
    assistantScaffold.openDrawer();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('محادثة جديدة'), findsOneWidget);
    expect(find.textContaining('سجل المحادثات'), findsOneWidget);

    await drainSqfliteTimers(tester);
  });

  testWidgets(
      'SadeedMarkdownView renders headings, lists, quotes, tables, and code blocks',
      (WidgetTester tester) async {
    const sampleMd = '''
# عنوان الدرس
فقرة تحتوي على **نص عريض** و `code_token`.

- نقطة أولى
1. خطوة مرقمة

> ملاحظة مهمة للدراسة

| المفهوم | الشرح |
|---|---|
| الخلية | وحدة البناء |

```dart
void main() => print('Sadeed');
```
''';

    await tester.pumpWidget(
      MaterialApp(
        theme: SadeedTheme.lightTheme(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: SadeedMarkdownView(data: sampleMd),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('عنوان الدرس'), findsOneWidget);
    expect(find.textContaining('الخلية'), findsOneWidget);
    expect(find.text('dart'), findsOneWidget);
    expect(find.text('نسخ'), findsOneWidget);
  });

  testWidgets('SadeedLogo and SettingsSheet render cleanly',
      (WidgetTester tester) async {
    Locale selected = const Locale('ar');
    await tester.pumpWidget(
      MaterialApp(
        locale: selected,
        theme: SadeedTheme.lightTheme(),
        home: Scaffold(
          body: Column(
            children: [
              const SadeedLogo(size: 64),
              Expanded(
                child: SingleChildScrollView(
                  child: SettingsSheet(
                    currentLocale: selected,
                    onLocaleChanged: (loc) => selected = loc,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('English (LTR)'), findsOneWidget);
    await tester.tap(find.text('English (LTR)'));
    await tester.pumpAndSettle();
    expect(selected, const Locale('en'));
  });

  testWidgets(
      'Responsive mobile sizes (320px, 375px, 412px) render without overflow',
      (WidgetTester tester) async {
    for (final width in [320.0, 375.0, 412.0]) {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(const SadidApp());
      await pumpPastSplash(tester);

      await tester.tap(find.text('المساعد'));
      await tester.pump(const Duration(milliseconds: 300));

      await drainSqfliteTimers(tester);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
