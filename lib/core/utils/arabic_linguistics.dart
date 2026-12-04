/// Lightweight Arabic Linguistic Engine for on-device RAG
/// Handles Arabic normalization, light stemming, and bidirectional synonym expansion
class ArabicLinguistics {
  // Tashkeel / Harakat regex
  static final RegExp _harakatRegex = RegExp(r'[\u064B-\u0652\u0670]');
  static final RegExp _tatweelRegex = RegExp(r'\u0640');
  static final RegExp _punctuationRegex = RegExp(r'[،.؛:!؟?()\[\]{}\-_\/\\]');

  /// Common Arabic synonym clusters (bidirectional expansion)
  static final Map<String, List<String>> _synonymClusters = {
    // Fruits & Food & Dialects
    'بطيخ': ['حبحب', 'جح', 'رقي', 'دلاع', 'watermelon'],
    'حبحب': ['بطيخ', 'جح', 'رقي', 'دلاع', 'watermelon'],
    'جح': ['بطيخ', 'حبحب', 'رقي', 'دلاع', 'watermelon'],
    'رقي': ['بطيخ', 'حبحب', 'جح', 'دلاع', 'watermelon'],
    'دلاع': ['بطيخ', 'حبحب', 'جح', 'رقي', 'watermelon'],
    'طماطم': ['بندورة', 'قوطة', 'tomato'],
    'بندورة': ['طماطم', 'قوطة', 'tomato'],
    'خبز': ['عيش', 'رغيف', 'قرص'],

    // AI, Computing, & Technical Terms (Bilingual)
    'تعلم': ['تعليم', 'دراسة', 'learning', 'machine'],
    'الي': ['ذاتي', 'صناعي', 'الكتروني', 'machine'],
    'التعلم الالي': ['تعلم الالة', 'تعلم الالي', 'machine learning', 'ml'],
    'تعلم الالة': ['التعلم الالي', 'تعلم الالي', 'machine learning', 'ml'],
    'machine': ['الة', 'جهاز', 'تعلم الالي', 'learning'],
    'learning': ['تعلم', 'تعليم', 'دراسة', 'machine learning'],
    'ai': ['ذكاء اصطناعي', 'ذكاء الي', 'artificial intelligence'],
    'artificial': ['اصطناعي', 'صناعي'],
    'intelligence': ['ذكاء', 'فطنة'],
    'الذكاء الاصطناعي': ['ذكاء صناعي', 'ذكاء الي', 'artificial intelligence', 'ai'],
    'ذكاء اصطناعي': ['الذكاء الاصطناعي', 'artificial intelligence', 'ai'],
    'قواعد البيانات': ['قاعدة بيانات', 'بيانات', 'database', 'dbms', 'sql'],
    'قاعدة بيانات': ['قواعد البيانات', 'database', 'dbms'],
    'database': ['قواعد البيانات', 'قاعدة بيانات', 'بيانات', 'sql'],
    'شبكات': ['شبكة', 'network', 'networks', 'networking'],
    'شبكة': ['شبكات', 'network', 'networking'],
    'خوارزمية': ['خوارزميات', 'algorithm', 'algorithms'],
    'algorithm': ['خوارزمية', 'خوارزميات'],
    'برمجة': ['تطوير', 'اكواد', 'كود', 'programming', 'code', 'coding'],
    'حاسوب': ['كمبيوتر', 'جهاز', 'لابتوب', 'حاسب', 'computer'],
    'كمبيوتر': ['حاسوب', 'جهاز', 'لابتوب', 'computer'],
    'computer': ['حاسوب', 'كمبيوتر', 'حاسب'],

    // Education & Study
    'طالب': ['تلميذ', 'دارس', 'متعلم', 'باحث'],
    'تلميذ': ['طالب', 'دارس', 'متعلم'],
    'معلم': ['استاذ', 'مدرس', 'مدرب', 'دكتور', 'محاضر'],
    'استاذ': ['معلم', 'مدرس', 'مدرب', 'دكتور', 'محاضر'],
    'مدرس': ['معلم', 'استاذ', 'مدرب', 'دكتور'],
    'اختبار': ['امتحان', 'تقييم', 'فحص', 'سبر', 'كويز'],
    'امتحان': ['اختبار', 'تقييم', 'فحص', 'سبر'],
    'درس': ['محاضرة', 'فصل', 'وحدة', 'مبحث', 'جلسة'],
    'محاضرة': ['درس', 'فصل', 'جلسة'],
    'كتاب': ['ملف', 'مستند', 'مذكرة', 'مرجع', 'مقرر', 'ملزمة'],
    'ملف': ['كتاب', 'مستند', 'مذكرة', 'مرجع', 'بي دي اف'],
    'مستند': ['ملف', 'كتاب', 'مذكرة', 'وثيقة'],
    'وثيقة': ['مستند', 'ملف', 'صك', 'سجل'],
    'شرح': ['توضيح', 'تفسير', 'بيان', 'تبسيط', 'تفصيل'],
    'توضيح': ['شرح', 'تفسير', 'بيان', 'تبسيط'],
    'تفسير': ['شرح', 'توضيح', 'تاويل', 'بيان'],
    'تبسيط': ['تسهيل', 'تيسير', 'توضيح', 'شرح'],
    'فهم': ['استيعاب', 'ادراك', 'معرفة', 'دراية'],
    'استيعاب': ['فهم', 'ادراك', 'حفظ'],
    'تلخيص': ['موجز', 'ملخص', 'خلاصة', 'ايجاز', 'مختصر'],
    'ملخص': ['موجز', 'تلخيص', 'خلاصة', 'مختصر'],
    'سؤال': ['استفسار', 'طلب', 'مسالة', 'استيضاح'],
    'جواب': ['اجابة', 'حل', 'رد'],
    'اجابة': ['جواب', 'حل', 'رد'],

    // Technology & Concepts
    'هاتف': ['جوال', 'موبايل', 'تلفون', 'محمول'],
    'جوال': ['هاتف', 'موبايل', 'تلفون'],
    'سيارة': ['مركبة', 'عربة', 'سيارات'],
    'مركبة': ['سيارة', 'عربة'],
    'بيانات': ['معلومات', 'احصائيات', 'مدخلات'],
    'معلومات': ['بيانات', 'حقائق', 'تفاصيل'],
    'تطبيق': ['برنامج', 'منصة', 'سوفتوير', 'نظام'],
    'برنامج': ['تطبيق', 'منصة', 'نظام'],
    'ذكاء': ['فطنة', 'نباهة', 'عبقرية'],
    'اصطناعي': ['صناعي', 'الي', 'روبوتي'],
    'واجهة': ['شاشة', 'عرض', 'مظهر'],
    'مشكلة': ['خلل', 'خطأ', 'عطل', 'اشكال', 'عائق', 'معضلة'],
    'خطأ': ['مشكلة', 'خلل', 'عطل', 'غلط'],
    'حل': ['معالجة', 'اصلاح', 'علاج', 'مخرج'],
    'طريقة': ['اسلوب', 'منهج', 'كيفية', 'الية', 'مسار'],
    'كيفية': ['طريقة', 'اسلوب', 'الية'],
    'سبب': ['علة', 'داعي', 'مبرر', 'باعث'],
    'نتيجة': ['محصلة', 'اثر', 'عاقبة', 'مآل'],
    'هدف': ['غاية', 'مقصد', 'مراد', 'طموح', 'وجهة'],
    'فكرة': ['مفهوم', 'نقطة', 'موضوع', 'خاطرة', 'راي'],
    'مفهوم': ['فكرة', 'معنى', 'مدلول', 'تعريف'],
    'تعريف': ['مفهوم', 'معنى', 'ايضاح'],
    'سرعة': ['عجلة', 'شطارة', 'فورية'],
    'سريع': ['فوري', 'عاجل', 'خفيف'],
    'صغير': ['ضئيل', 'بسيط', 'محدود', 'قليل'],
    'كبير': ['ضخم', 'واسع', 'هائل', 'كثير'],
    'مهم': ['رئيسي', 'اساسي', 'جوهري', 'بارز'],
    'اساسي': ['رئيسي', 'مهم', 'جوهري', 'محوري'],
  };

  /// Normalizes Arabic text for uniform matching:
  /// - Strips diacritics (Harakat)
  /// - Strips Tatweel (Kashida)
  /// - Normalizes Alef forms (أ, إ, آ -> ا)
  /// - Normalizes Yaa / Alef Maqsura (ى -> ي)
  /// - Normalizes Taa Marbuta (ة -> ه)
  static String normalize(String text) {
    if (text.isEmpty) return text;
    var res = text
        .replaceAll(_harakatRegex, '')
        .replaceAll(_tatweelRegex, '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي');
    return res.trim().toLowerCase();
  }

  /// Performs light Arabic stemming by stripping common prefixes and suffixes
  static String stemWord(String word) {
    var w = normalize(word);
    if (w.length <= 3) return w;

    // Remove common prefixes: كال, بال, فال, ولل, فلل, لل, ال
    if (w.startsWith('كال') || w.startsWith('بال') || w.startsWith('فال')) {
      w = w.substring(3);
    } else if (w.startsWith('ولل') || w.startsWith('فلل')) {
      w = w.substring(3);
    } else if (w.startsWith('لل') && w.length > 3) {
      w = w.substring(2);
    } else if (w.startsWith('ال') && w.length > 3) {
      w = w.substring(2);
    } else if (w.startsWith('و') && w.length > 3 && !w.startsWith('وا')) {
      w = w.substring(1);
    } else if (w.startsWith('ف') && w.length > 3) {
      w = w.substring(1);
    } else if (w.startsWith('ب') && w.length > 3) {
      w = w.substring(1);
    }

    if (w.length <= 3) return w;

    // Remove common suffixes: هما, هما, كم, هم, هن, نا, ها, ات, ون, ين, يه, ي, ك, ه
    if (w.endsWith('هما') || w.endsWith('تما')) {
      w = w.substring(0, w.length - 3);
    } else if (w.endsWith('كم') || w.endsWith('هم') || w.endsWith('هن') || w.endsWith('نا') || w.endsWith('ها') || w.endsWith('ات') || w.endsWith('ون') || w.endsWith('ين') || w.endsWith('ية') || w.endsWith('يه')) {
      w = w.substring(0, w.length - 2);
    } else if (w.endsWith('ي') || w.endsWith('ك') || w.endsWith('ه')) {
      w = w.substring(0, w.length - 1);
    }

    return w;
  }

  /// Common Arabic stop words to exclude from lexical search expansion
  static const Set<String> _stopWords = {
    'في', 'من', 'على', 'الي', 'عن', 'مع', 'او', 'ثم', 'لكن', 'بل', 'ان',
    'ما', 'ماذا', 'هل', 'كيف', 'لماذا', 'متي', 'اين', 'كم', 'اي',
    'هذا', 'هذه', 'هؤلاء', 'ذلك', 'تلك', 'الذي', 'التي', 'الذين', 'اللاتي',
    'هو', 'هي', 'هم', 'هن', 'انا', 'انت', 'انتم', 'نحن', 'كان', 'كانت',
    'يكون', 'تكون', 'قد', 'لقد', 'لا', 'لم', 'لن', 'كل', 'بعض', 'غير',
    'وش', 'ايش', 'ليه', 'ليش', 'وين', 'شلون', 'عشان', 'بس', 'يعني', 'فيه',
    'يا', 'والله', 'طيب', 'اوكي', 'تمام',
  };

  /// Given a query, returns a rich set of expanded search terms:
  /// Includes normalized tokens, stems, and all bidirectional synonyms,
  /// while filtering out common stop words (unless all tokens are stop words).
  static Set<String> expandQuery(String query) {
    final expanded = <String>{};
    final cleaned = query.replaceAll(_punctuationRegex, ' ');
    final tokens = cleaned
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    final contentTokens = <String>[];
    for (final token in tokens) {
      final norm = normalize(token);
      if (norm.length >= 2 && !_stopWords.contains(norm)) {
        contentTokens.add(norm);
      }
    }

    // If every word was a stop word (e.g. "ما هذا؟"), return empty so we don't match random pages
    if (contentTokens.isEmpty) {
      return expanded;
    }

    for (final norm in contentTokens) {
      expanded.add(norm);
      final stem = stemWord(norm);
      if (stem.length >= 2 && !_stopWords.contains(stem)) {
        expanded.add(stem);
      }

      // Check direct synonyms
      final directSynonyms = _synonymClusters[norm];
      if (directSynonyms != null) {
        for (final s in directSynonyms) {
          final normS = normalize(s);
          expanded.add(normS);
          expanded.add(stemWord(normS));
        }
      }

      // Check stem synonyms
      final stemSynonyms = _synonymClusters[stem];
      if (stemSynonyms != null) {
        for (final s in stemSynonyms) {
          final normS = normalize(s);
          expanded.add(normS);
          expanded.add(stemWord(normS));
        }
      }
    }

    return expanded;
  }

  /// Computes a lexical match score between expanded query terms and chunk text.
  /// Returns a score between 0.0 and 1.0.
  static double scoreText(Set<String> expandedQueryTerms, String chunkText) {
    if (expandedQueryTerms.isEmpty || chunkText.isEmpty) return 0.0;

    final normChunk = normalize(chunkText);
    final chunkTokens = normChunk.replaceAll(_punctuationRegex, ' ').split(RegExp(r'\s+'));
    final chunkTokenSet = <String>{};
    for (final t in chunkTokens) {
      if (t.isNotEmpty) {
        chunkTokenSet.add(t);
        chunkTokenSet.add(stemWord(t));
      }
    }

    int matchCount = 0;
    for (final term in expandedQueryTerms) {
      // Check full word match or stem match or substring
      if (chunkTokenSet.contains(term) || normChunk.contains(term)) {
        matchCount++;
      }
    }

    return (matchCount / (expandedQueryTerms.length)).clamp(0.0, 1.0);
  }
}
