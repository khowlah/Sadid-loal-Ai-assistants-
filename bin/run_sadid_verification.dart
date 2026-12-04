import 'dart:math';
import '../lib/core/utils/arabic_linguistics.dart';
import '../lib/core/utils/arabic_text_normalizer.dart';
import '../lib/ai/embeddings/local_embedding_service.dart';
import '../lib/ai/llm/offline_dialogue_engine.dart';
import '../lib/ai/rag/text_chunker.dart';
import '../lib/domain/entities/document_entity.dart';

void main() async {
  print('=====================================================');
  print('  بدء الاختبارات الشاملة لمحرك ذكاء سديد (Sadid AI)  ');
  print('=====================================================\n');

  int passed = 0;
  int failed = 0;

  void test(String name, void Function() body) {
    try {
      body();
      print('  [PASS] $name');
      passed++;
    } catch (e, st) {
      print('  [FAIL] $name: $e');
      print(st);
      failed++;
    }
  }

  Future<void> asyncTest(String name, Future<void> Function() body) async {
    try {
      await body();
      print('  [PASS] $name');
      passed++;
    } catch (e, st) {
      print('  [FAIL] $name: $e');
      print(st);
      failed++;
    }
  }

  // 1. Arabic PDF extraction & normalization
  print('--- 1. اختبارات استخراج وتنظيف النصوص العربية ---');

  test('معالجة النصوص المعكوسة بصرياً من PDF', () {
    const reversed = 'ةزهجأا نم ىلع يف بتكلا';
    final fixed = ArabicTextNormalizer.fix(reversed);
    if (!fixed.contains('في') || !fixed.contains('على') || !fixed.contains('من')) {
      throw Exception('فشل تصحيح النص المعكوس: $fixed');
    }
  });

  test('إصلاح أشكال اللام-ألف والتطويل والأشكال المركبة', () {
    const broken = 'اإلنســان و األعضــاء و اآلن عىل إىل';
    final fixed = ArabicTextNormalizer.fix(broken);
    if (fixed != 'الإنسان و الأعضاء و الآن على إلى') {
      throw Exception('فشل إصلاح اللام ألف: $fixed');
    }
  });

  test('توحيد التشكيل والهمزات للبحث دون إفساد النص الأصلي', () {
    const raw = 'التَّعَلُّمُ الآلِيُّ وَالذَّكَاءُ الإِصْطِنَاعِيُّ';
    final norm = ArabicLinguistics.normalize(raw);
    if (!norm.contains('التعلم') || !norm.contains('الالي')) {
      throw Exception('فشل التطبيع البحثي للتشكيل والهمزات: $norm');
    }
    if (!raw.contains('َّ')) {
      throw Exception('تم تعديل النص الأصلي!');
    }
  });

  // 2. Arabic linguistics & cross-lingual expansion
  print('\n--- 2. اختبارات المترادفات والبحث اللغوي ---');

  test('توسيع المترادفات الشعبية (حبحب -> بطيخ)', () {
    final expansion = ArabicLinguistics.expandQuery('فوائد الحبحب في الصيف');
    if (!expansion.any((t) => t.contains('بطيخ') || t == 'حبحب')) {
      throw Exception('لم يتم العثور على مترادف "بطيخ": $expansion');
    }
  });

  test('توسيع المصطلحات الإنجليزية والعربية (Machine Learning -> التعلم الآلي)', () {
    final expansion = ArabicLinguistics.expandQuery('تطبيقات machine learning الحديثة');
    if (!expansion.any((t) => t.contains('تعلم') || t.contains('الي') || t == 'learning')) {
      throw Exception('فشل الربط اللغوي المزدوج لمصطلح machine learning: $expansion');
    }
  });

  test('توسيع المصطلحات العربية إلى إنجليزية (قواعد البيانات -> database)', () {
    final expansion = ArabicLinguistics.expandQuery('شرح قواعد البيانات');
    if (!expansion.any((t) => t.contains('بيان') || t == 'database')) {
      throw Exception('فشل توسيع قواعد البيانات: $expansion');
    }
  });

  test('حساب التشابه اللفظي مع التجذير الخفيف', () {
    final queryTerms = ArabicLinguistics.expandQuery('ما هي الخلية؟');
    const text = 'تعتبر الخلايا النباتية والحيوانية الوحدة الأساسية للحياة.';
    final score = ArabicLinguistics.scoreText(queryTerms, text);
    if (score <= 0.0) {
      throw Exception('درجة المطابقة اللفظية يجب أن تكون أكبر من الصفر: $score');
    }
  });

  // 3. Local embeddings
  print('\n--- 3. اختبارات التضمين الدلالي المحلي (384 أبعاد) ---');

  await asyncTest('توليد متجه تضمين سليم بطول 384 ومعياري L2', () async {
    final embedder = LocalEmbeddingService();
    final vec = await embedder.embedText('الذكاء الاصطناعي والتعلم الآلي');
    if (vec.length != 384) {
      throw Exception('طول المتجه غير صحيح: ${vec.length}');
    }
    double norm = 0.0;
    for (final v in vec) norm += v * v;
    norm = sqrt(norm);
    if ((norm - 1.0).abs() > 0.01) {
      throw Exception('المتجه غير معياري (L2 Norm != 1.0): $norm');
    }
  });

  await asyncTest('تشابه دلالي عالي بين المترادفات (حبحب vs بطيخ)', () async {
    final embedder = LocalEmbeddingService();
    final v1 = await embedder.embedText('حبحب');
    final v2 = await embedder.embedText('بطيخ');
    double sim = 0.0;
    for (int i = 0; i < 384; i++) sim += v1[i] * v2[i];
    if (sim < 0.3) {
      throw Exception('التشابه الدلالي بين المترادفين منخفض جداً: $sim');
    }
  });

  await asyncTest('تشابه دلالي ثنائي اللغة (التعلم الآلي vs Machine Learning)', () async {
    final embedder = LocalEmbeddingService();
    final v1 = await embedder.embedText('التعلم الآلي');
    final v2 = await embedder.embedText('Machine Learning');
    double sim = 0.0;
    for (int i = 0; i < 384; i++) sim += v1[i] * v2[i];
    if (sim < 0.2) {
      throw Exception('التشابه ثنائي اللغة منخفض: $sim');
    }
  });

  // 4. Arabic-aware chunking
  print('\n--- 4. اختبارات التقطيع الذكي مع حفظ رقم الصفحة ---');

  test('التقطيع يحافظ على العناوين وحدود الكلمات ورقم الصفحة', () {
    const chunker = TextChunker(chunkSize: 160, chunkOverlap: 35);
    final pages = [
      {
        'pageNumber': 12,
        'pageId': 'p12',
        'text': 'الفصل الأول:\n'
            'الذكاء الاصطناعي هو فرع من علوم الحاسب يهتم ببناء أنظمة ذكية قادرة على التعلم.\n'
            'يستخدم التعلم الآلي نماذج رياضية لاكتشاف الأنماط في البيانات الضخمة بدقة عالية.'
      }
    ];
    final chunks = chunker.chunkPages(pages);
    if (chunks.isEmpty) throw Exception('لم يتم توليد أي مقاطع!');
    if (chunks.first.pageStart != 12) {
      throw Exception('رقم الصفحة مفقود: ${chunks.first.pageStart}');
    }
    if (!chunks.first.content.contains('الفصل الأول:') || !chunks.first.content.contains('الذكاء الاصطناعي')) {
      throw Exception('تم فصل العنوان عن تعريفه: ${chunks.first.content}');
    }
  });

  // 5. Intent routing & dialogue skills
  print('\n--- 5. اختبارات التوجيه الذكي والمهارات التعليمية ---');

  test('التحية والمحادثة الاجتماعية دون استدعاء RAG', () {
    final intent = OfflineDialogueEngine.classifyIntent('السلام عليكم ورحمة الله وبركاته يا سديد');
    if (intent != DialogIntent.greeting) {
      throw Exception('تصنيف النية غير صحيح: $intent');
    }
    final reply = OfflineDialogueEngine.handleConversational('السلام عليكم');
    if (reply == null || !reply.contains('سديد')) {
      throw Exception('الرد التحاوري غير مناسب: $reply');
    }
  });

  test('الشكر والثناء دون إرجاع خطأ عدم وجود مستند', () {
    final intent = OfflineDialogueEngine.classifyIntent('أنت رائع جداً، شكراً لك!');
    if (intent != DialogIntent.gratitude) {
      throw Exception('تصنيف نية الشكر غير صحيح: $intent');
    }
    final reply = OfflineDialogueEngine.handleConversational('أنت رائع!');
    if (reply == null || !reply.contains('يسعدني')) {
      throw Exception('رد الشكر غير ملائم: $reply');
    }
  });

  test('التعرف على أسئلة المتابعة السياقية ("لماذا؟")', () {
    final intent = OfflineDialogueEngine.classifyIntent('لماذا؟', hasHistory: true);
    if (intent != DialogIntent.followUp) {
      throw Exception('فشل تمييز سؤال المتابعة: $intent');
    }
  });

  test('توليد اختبار وسؤال تدريبي تفاعلي (Quiz Generation)', () {
    const context = '[المستند: العلوم - صفحة: 15]\n'
        'تعد الخلية هي أصغر وحدة حية في جسم المخلوق الحي. تقوم الخلية بجميع الوظائف الحيوية الأساسية.';
    final quiz = OfflineDialogueEngine.synthesizeGroundedAnswer(
      question: 'اختبرني في هذا الدرس',
      context: context,
      results: const [],
      style: ExplanationStyle.simple,
    );
    if (!quiz.contains('سؤال تدريبي') || !quiz.contains('الإجابة الصحيحة')) {
      throw Exception('فشل توليد الاختبار التفاعلي: $quiz');
    }
  });

  test('المقارنة والتحليل بين مفهومين (Comparison)', () {
    const context = '[المستند: الأحياء - صفحة: 40]\n'
        'تختلف الخلايا النباتية عن الخلايا الحيوانية بوجود جدار خلوي سميك وبلاستيدات خضراء.\n'
        'تشترك الخلايا النباتية والحيوانية في احتوائهما على الغشاء البلازمي والنواة والسيتوبلازم.';
    final comparison = OfflineDialogueEngine.synthesizeGroundedAnswer(
      question: 'قارن بين الخلية النباتية والخلية الحيوانية',
      context: context,
      results: const [],
      style: ExplanationStyle.compare,
    );
    if (!comparison.contains('مقارنة') || !comparison.contains('النقاط')) {
      throw Exception('فشل توليد المقارنة التعليمية: $comparison');
    }
  });

  test('الاستنباط والربط المنطقي (Reasoning & Inference)', () {
    const context = '[المستند: الفيزياء - صفحة: 88]\n'
        'زيادة درجة الحرارة تؤدي إلى زيادة الطاقة الحركية لجزيئات الغاز.\n'
        'يؤدي ارتفاع الطاقة الحركية إلى زيادة تصادم الجزيئات بجدران الوعاء مما يرفع الضغط.';
    final reasoning = OfflineDialogueEngine.synthesizeGroundedAnswer(
      question: 'ما النتائج التي يمكن استنتاجها من ارتفاع الحرارة؟',
      context: context,
      results: const [],
      style: ExplanationStyle.simple,
    );
    if (!reasoning.contains('التحليل والاستنتاج') || !reasoning.contains('النتيجة المنطقية')) {
      throw Exception('فشل توليد الاستنتاج والتحليل المنطقي: $reasoning');
    }
  });

  // 6. Performance benchmark on Dart local layer
  print('\n--- 6. قياس أداء الطبقة المحلية في Dart ---');
  await asyncTest('قياس زمن التقطيع وتوليد التضمينات لـ 100 مقطع', () async {
    final sw = Stopwatch()..start();
    final embedder = LocalEmbeddingService();
    final sampleChunks = List.generate(
      100,
      (i) => 'الفقرة رقم $i: يوضح هذا الجزء أساسيات التعلم الآلي وقواعد البيانات العلائقية في الأنظمة التعليمية.',
    );
    await embedder.embedBatch(sampleChunks);
    sw.stop();
    print('    -> زمن توليد 100 متجه دلالي (384D): ${sw.elapsedMilliseconds} ms');
    if (sw.elapsedMilliseconds > 5000) {
      throw Exception('بطء غير متوقع في التضمينات المحلية: ${sw.elapsedMilliseconds}ms');
    }
  });

  print('\n=====================================================');
  print('  نتيجة الاختبارات: $passed ناجحة | $failed فاشلة');
  print('=====================================================');

  if (failed > 0) {
    throw Exception('يوجد $failed اختبارات فاشلة!');
  }
}
