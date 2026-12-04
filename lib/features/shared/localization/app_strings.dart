import 'package:flutter/material.dart';

/// Lightweight presentation-only bilingual strings (Arabic RTL & English LTR).
/// Arabic labels preserve existing wording where tests or users expect them.
class SadeedStrings {
  final bool isEnglish;

  const SadeedStrings._(this.isEnglish);

  factory SadeedStrings.of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return SadeedStrings._(code == 'en');
  }

  String t(String ar, String en) => isEnglish ? en : ar;

  // App identity
  String get appTitle => t('سديد — رفيق دراستك الشخصي', 'Sadeed — Your AI Study Companion');
  String get brandShort => t('سديد', 'Sadeed');
  String get brandSubtitle => t('رفيق دراستك الذكي', 'Your AI Study Companion');
  String get offlineBadge => t('100% محلي بدون إنترنت', '100% Offline & Private');

  // Bottom Navigation (keep exact Arabic strings used in tests)
  String get navHome => t('الرئيسية', 'Home');
  String get navLibrary => t('مكتبتي', 'Library');
  String get navAssistant => t('المساعد', 'Assistant');
  String get navStudy => t('اختبر نفسك', 'Study');
  String get navAchievements => t('الإنجازات', 'Achievements');

  // Common actions
  String get refresh => t('تحديث', 'Refresh');
  String get settings => t('الإعدادات', 'Settings');
  String get cancel => t('إلغاء', 'Cancel');
  String get save => t('حفظ', 'Save');
  String get delete => t('حذف', 'Delete');
  String get close => t('إغلاق', 'Close');
  String get ok => t('حسناً', 'OK');
  String get copy => t('نسخ', 'Copy');
  String get copied => t('تم النسخ إلى الحافظة', 'Copied to clipboard');
}
