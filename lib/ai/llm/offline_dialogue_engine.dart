import '../../core/utils/arabic_linguistics.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../domain/entities/document_entity.dart';
import '../embeddings/local_embedding_service.dart';

enum DialogIntent {
  greeting,
  identity,
  gratitude,
  farewell,
  frustration,
  smallTalk,
  clarification,
  exampleRequest,
  summarize,
  quiz,
  comparison,
  reasoning,
  followUp,
  documentQuery,
}

class OfflineDialogueEngine {
  static final RegExp _docTagRegex = RegExp(r'\[المستند:[^\]]*\]\s*');
  static Map<DialogIntent, List<double>>? _semanticPrototypes;

  static const Map<DialogIntent, String> _prototypeTexts = {
    DialogIntent.summarize:
        'لخص هذا أعطني الزبدة أهم النقاط المختصر المفيد خلاصة الموضوع summarize this give me the main points short version bottom line',
    DialogIntent.clarification:
        'ما فهمت لم أفهم وضح أكثر بسطها اشرح مرة ثانية ما معنى هذا صعب what does this mean I did not understand explain again',
    DialogIntent.exampleRequest:
        'أعطني مثال هات مثال مثال واقعي من الحياة مثل إيش give me an example real life example',
    DialogIntent.smallTalk:
        'كيف حالك أهلا مرحبا ما رأيك ندرس اليوم كيف أنظم وقتي طفشان تعبان محبط how are you let us study today',
    DialogIntent.followUp:
        'اشرح النوع الثاني كمل التفاصيل المزيد لماذا وكيف هذا هذه الأول الثاني الثالث explain the second type tell me more',
  };

  /// Returns true when the user explicitly asks about an attached file/document/page/chapter.
  static bool isExplicitDocumentRequest(String input) {
    final norm = ArabicLinguistics.normalize(input).toLowerCase();
    final docCueRegex = RegExp(
      r'(?:في الملف|من الملف|في المستند|من المستند|في الكتاب|من الكتاب|في المرجع|في المحاضره|في السلايد|في الورقه|ماذا يقول الملف|ما ورد في|حسب الملف|حسب المستند|صفحه\s*\d+|الفصل\s*(?:الأول|الاول|الثاني|الثالث|\d+)|in the file|in the document|in the pdf|what does the document say|according to the file|page\s*\d+|chapter\s*\d+)',
    );
    return docCueRegex.hasMatch(norm);
  }

  /// Returns true when the user wants document facts combined with general explanation or real-life examples.
  static bool isHybridRequest(String input, ExplanationStyle style) {
    if (style == ExplanationStyle.realLifeExample ||
        style == ExplanationStyle.beginner ||
        style == ExplanationStyle.stepByStep) {
      return true;
    }
    final norm = ArabicLinguistics.normalize(input).toLowerCase();
    return RegExp(
      r'(?:مثال من الحياة|مثال واقعي|اشرح.*بمثال|بسط.*مع مثال|اشرح أكثر|توسع|from real life|real.?life example|explain.*example|in simple terms)',
    ).hasMatch(norm);
  }

  static bool isConversationalIntent(DialogIntent intent) {
    return intent == DialogIntent.greeting ||
        intent == DialogIntent.identity ||
        intent == DialogIntent.gratitude ||
        intent == DialogIntent.farewell ||
        intent == DialogIntent.frustration ||
        intent == DialogIntent.smallTalk;
  }

  /// Semantic + structural intent classifier that avoids overdependence on fixed keyword lists.
  static Future<DialogIntent> classifyIntentSemantic(
    String input, {
    bool hasHistory = false,
    LocalEmbeddingService? embeddingService,
  }) async {
    final ruleIntent = classifyIntent(input, hasHistory: hasHistory);
    if (ruleIntent != DialogIntent.documentQuery) {
      return ruleIntent;
    }

    final norm = ArabicLinguistics.normalize(input)
        .replaceAll(RegExp(r'[؟?!.,،؛:]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (hasHistory) {
      final hasAnaphora = RegExp(
        r'(?:هذا|هذه|ذلك|تلك|الأول|الاول|الثاني|الثانية|الثالث|النوع|القسم|النقطة|the second|the first|this|that|its)',
        caseSensitive: false,
      ).hasMatch(norm);
      if (hasAnaphora && norm.split(' ').length <= 9) {
        return DialogIntent.followUp;
      }
    }

    if (embeddingService != null && norm.isNotEmpty) {
      _semanticPrototypes ??= {
        for (final entry in _prototypeTexts.entries)
          entry.key: await embeddingService.embedText(entry.value),
      };

      final queryVec = await embeddingService.embedText(input);
      DialogIntent? bestIntent;
      double bestSim = 0.0;

      for (final entry in _semanticPrototypes!.entries) {
        if (entry.key == DialogIntent.followUp && !hasHistory) continue;
        double dot = 0.0;
        for (int i = 0; i < queryVec.length && i < entry.value.length; i++) {
          dot += queryVec[i] * entry.value[i];
        }
        if (dot > bestSim) {
          bestSim = dot;
          bestIntent = entry.key;
        }
      }

      if (bestIntent != null && bestSim >= 0.34) {
        return bestIntent;
      }
    }

    return DialogIntent.documentQuery;
  }

  /// Checks whether [phrase] appears as a whole word/phrase in [norm] rather than
  /// as an accidental substring inside an unrelated Arabic word (e.g., "ركز" inside "مركز").
  static bool _containsWholePhrase(String norm, String phrase) {
    final escaped = RegExp.escape(phrase);
    return RegExp('(?:^|\\s)$escaped(?:\\s|\$)').hasMatch(norm);
  }

  /// Detects the user's conversational intent in natural Arabic (MSA & dialects).
  static DialogIntent classifyIntent(String input, {bool hasHistory = false}) {
    final norm = ArabicLinguistics.normalize(input)
        .replaceAll(RegExp(r'[؟?!.,،؛:]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (norm.isEmpty) return DialogIntent.smallTalk;

    // 1. Frustration / Banter ("ما تفهم", "هل انت غبي", "كلامك ملخبط")
    // Use whole-word/phrase matching so scientific terms like "مركز" or "صعوبات" are never misrouted.
    const frustrationPhrases = [
      'غبي', 'تستهبل', 'تستعبط', 'ما تفهم', 'ماتفهم', 'مو فاهم علي',
      'ما عندك سالفه', 'ملخبط', 'خربوطي', 'كلام فاضي', 'وش ذا', 'ايش هذا',
      'مو هذا', 'مش هذا', 'ركز', 'انتبه', 'صحصح', 'وش جاب', 'ليش كذا',
      'تكلم عربي', 'جوابك غلط', 'اجابتك غلط', 'غلطان', 'مخرف', 'ضائع',
    ];
    for (final p in frustrationPhrases) {
      if (_containsWholePhrase(norm, p)) {
        return DialogIntent.frustration;
      }
    }

    // 2. Farewell
    const farewellPhrases = [
      'مع السلامه', 'باي', 'وداعا', 'اشوفك بعدين', 'تصبح على خير', 'في امان الله', 'يلا سلام',
    ];
    for (final p in farewellPhrases) {
      if (norm == p || norm.startsWith('$p ')) {
        return DialogIntent.farewell;
      }
    }

    // 3. Gratitude / Praise (only when the message is primarily conversational, not a long topic question)
    const gratitudePhrases = [
      'شكرا', 'مشكور', 'يعطيك العافيه', 'جزاك الله', 'تسلم', 'ما قصرت',
      'الله يسعدك', 'ممتاز', 'رهيب', 'كفو', 'احسنت', 'برافو', 'عظيم', 'انت رائع',
      'انت رايع', 'رائع', 'رايع', 'كفيت', 'وفيت', 'تسلم ايدك', 'الله يعطيك',
    ];
    if (norm.split(' ').length <= 6) {
      for (final p in gratitudePhrases) {
        if (_containsWholePhrase(norm, p) || norm.startsWith('$p ')) {
          return DialogIntent.gratitude;
        }
      }
    }

    // 4. Greeting
    const greetingPhrases = [
      'مرحبا', 'اهلا', 'اهلين', 'السلام عليكم', 'وعليكم السلام',
      'صباح الخير', 'مساء الخير', 'هلا', 'حيالله', 'يا هلا', 'سلام',
      'هاي', 'الو',
    ];
    for (final p in greetingPhrases) {
      if (norm == p || norm.startsWith('$p ')) {
        return DialogIntent.greeting;
      }
    }

    // 5. Identity / Capabilities
    if (_containsWholePhrase(norm, 'من انت') ||
        norm.contains('ما هو اسمك') ||
        norm.contains('وش اسمك') ||
        norm.contains('وش تسوي') ||
        norm.contains('ايش تسوي') ||
        norm.contains('كيف تساعدني') ||
        _containsWholePhrase(norm, 'وظيفتك') ||
        norm.contains('تشتغل بدون نت') ||
        _containsWholePhrase(norm, 'اوفلاين')) {
      return DialogIntent.identity;
    }

    // 6. Quiz / Assessment Request
    if (_containsWholePhrase(norm, 'اختبرني') ||
        _containsWholePhrase(norm, 'كويز') ||
        norm.contains('اعطني سؤال') ||
        norm.contains('عطني سؤال') ||
        norm.contains('اسئلة تدريبية') ||
        norm.contains('سؤال تدريبي') ||
        norm.contains('اختبار قصير') ||
        norm.startsWith('اسالني')) {
      return DialogIntent.quiz;
    }

    // 7. Comparison Request
    if (norm.contains('قارن بين') ||
        norm.contains('مقارنة بين') ||
        norm.contains('الفرق بين') ||
        norm.contains('فروق بين') ||
        norm.contains('اوجه الشبه')) {
      return DialogIntent.comparison;
    }

    // 8. Reasoning & Inference Request
    if (norm.contains('ما النتائج') ||
        norm.contains('ماذا نستنتج') ||
        _containsWholePhrase(norm, 'استنتاج') ||
        norm.contains('ما العلاقة') ||
        norm.contains('ما الرابط') ||
        _containsWholePhrase(norm, 'استنبط') ||
        norm.startsWith('علل ') ||
        norm.startsWith('فسر سبب')) {
      return DialogIntent.reasoning;
    }

    // 9. Friendly small talk
    const smallTalkPhrases = [
      'كيف حالك', 'شلونك', 'وش اخبارك', 'شخبارك', 'اخبارك', 'عامل ايه',
      'ازيك', 'موجود', 'تسمعني', 'صاحي', 'تحبني', 'طفشان', 'ملل',
      'ممكن نتكلم', 'ابي اسولف', 'ممكن سؤال', 'عندي سؤال', 'تقدر تساعدني',
    ];
    for (final p in smallTalkPhrases) {
      if (_containsWholePhrase(norm, p)) {
        return DialogIntent.smallTalk;
      }
    }

    if (norm == 'تمام' || norm == 'طيب' || norm == 'اوكي' || norm == 'زين' || norm == 'حلو' || norm == 'ماشي') {
      return DialogIntent.smallTalk;
    }

    // 10. Clarification / "ما فهمت"
    const clarificationPhrases = [
      'ما فهمت', 'مافهمت', 'ماني فاهم', 'مو فاهم', 'مش فاهم', 'ما استوعبت',
      'وضح اكثر', 'وضحلي', 'بسطها', 'بشكل ابسط', 'بطريقه اسهل', 'اسهل',
      'اشرح ثاني', 'اعد الشرح', 'عيد الشرح', 'ما وضحت', 'صعب',
    ];
    for (final p in clarificationPhrases) {
      if (_containsWholePhrase(norm, p)) {
        return DialogIntent.clarification;
      }
    }

    // 11. Example request
    if (norm.contains('اعطني مثال') ||
        norm.contains('عطني مثال') ||
        norm.contains('هات مثال') ||
        norm.contains('مثل ايش') ||
        norm.contains('مثال عليه') ||
        norm.contains('مثال عليها') ||
        norm == 'مثال' ||
        norm.startsWith('يعني ايش') ||
        norm.startsWith('يعني وش')) {
      return DialogIntent.exampleRequest;
    }

    // 12. Summarization request
    if (norm.startsWith('لخص') ||
        norm.startsWith('تلخيص') ||
        norm == 'الخلاصه' ||
        norm == 'الموجز' ||
        norm.contains('اعطني الزبده') ||
        norm.contains('اهم النقاط') ||
        _containsWholePhrase(norm, 'باختصار')) {
      return DialogIntent.summarize;
    }

    // 13. Context-dependent follow-up
    if (hasHistory) {
      const followUpCues = [
        'اشرحها', 'فسرها', 'كمل', 'المزيد', 'تفاصيل اكثر', 'تعمق',
        'وش وظيفتها', 'وش وظيفته', 'وش فايدتها', 'وش فايدته', 'ليش', 'لماذا',
        'كيف يعني', 'وبعدين', 'طيب والباقي', 'ما السبب', 'ما سببه', 'ما سببها',
      ];
      for (final p in followUpCues) {
        if (norm == p || norm.startsWith('$p ') || _containsWholePhrase(norm, p)) {
          return DialogIntent.followUp;
        }
      }
      if (norm.split(' ').length <= 2 && ArabicLinguistics.expandQuery(input).isEmpty) {
        return DialogIntent.followUp;
      }
    }

    return DialogIntent.documentQuery;
  }

  /// Generates a friendly, context-aware conversational response without hitting RAG when inappropriate.
  static String? handleConversational(
    String userQuery, {
    String? previousAssistantMessage,
    String? previousContext,
    String? lastUserQuestion,
    ExplanationStyle style = ExplanationStyle.simple,
  }) {
    final hasHistory =
        (previousAssistantMessage != null && previousAssistantMessage.trim().isNotEmpty) ||
        (previousContext != null && previousContext.trim().isNotEmpty);

    final intent = classifyIntent(userQuery, hasHistory: hasHistory);

    switch (intent) {
      case DialogIntent.greeting:
        return 'يا هلا ومرحباً بك! 👋\nأنا «سديد»، رفيقك الذكي للدراسة وأعمل معك 100% أوفلاين على جهازك.\n\nتقدر تسألني عن أي درس في ملفاتك، أو تطلب مني أبسط لك فكرة، أو نراجع ونختبر حفظك سوا. وش حاب نبدأ فيه اليوم؟';

      case DialogIntent.identity:
        return 'أنا «سديد» 🤖، مساعدك الدراسي الذكي الذي يعمل بالكامل محلياً على جهازك بدون إنترنت لحماية خصوصيتك.\n\nأقدر أساعدك في:\n• شرح المفاهيم الدراسية من ملفات الـ PDF مع أرقام الصفحات.\n• تبسيط الأفكار المعقدة بالخطوات والأمثلة الواقعية.\n• المقارنة بين النظريات وتلخيص الفصول.\n• اختبار فهمك بأسئلة تدريبية واختبارات قصيرة.';

      case DialogIntent.gratitude:
        return 'العفو يا بطل! 🌟 يسعدني جداً أن الشرح أفادك.\nإذا عندك أي سؤال ثاني أو حاب نراجع نقطة مرتبطة، أنا معك وجاهز!';

      case DialogIntent.farewell:
        return 'في أمان الله وحفظه! 👋 بالتوفيق في دراستك، وموجود هنا دائماً متى ما احتجتني.';

      case DialogIntent.frustration:
        final topicNote = (lastUserQuestion != null && lastUserQuestion.trim().isNotEmpty)
            ? '\n\nلاحظت أننا كنا نناقش موضوع: «$lastUserQuestion».'
            : '';
        return 'حقك عليّ ولا تزعل! 😅 واضح أنني لم أفهم قصدك تماماً أو أن النص كان يحتاج ترتيباً أوضح.$topicNote\n\nأنا أعمل محلياً على جهازك، فاكتب لي السؤال بوضوح أو حدد المفهوم مباشرة، وأبشر بشرح مرتب وسهل يناسبك!';

      case DialogIntent.smallTalk:
        final norm = ArabicLinguistics.normalize(userQuery);
        if (norm.contains('حال') || norm.contains('شلون') || norm.contains('اخبار')) {
          return 'الحمد لله بأفضل حال وجاهز أذاكر معك! 😊 أنت كيف حالك اليوم وكيف ماشية المذاكرة؟\nاختر أي درس في ملفاتك وخلنا نبدأ.';
        }
        if (norm.contains('طفشان') || norm.contains('ملل')) {
          return 'لا تشيل هم، المذاكرة تصير ممتعة لما نقسمها لخطوات خفيفة! 💡\nاختر فكرة واحدة بس وخلنا نبسطها سوا في دقيقتين.';
        }
        return 'أهلاً بك! أنا معك وجاهز أسمعك. 😊 اطرح أي سؤال دراسي أو موضوع حاب نفهمه سوا.';

      case DialogIntent.clarification:
        final sourceText = (previousContext != null && previousContext.trim().isNotEmpty)
            ? previousContext
            : (previousAssistantMessage ?? '');
        if (sourceText.trim().isNotEmpty) {
          return _simplifyAndRephrase(sourceText, topic: lastUserQuestion);
        }
        return 'ولا يهمك! 😊 اكتب لي المفهوم أو النقطة التي لم تتضح لك تماماً، وسأشرحها لك بأسلوب مبسط وواضح.';

      case DialogIntent.exampleRequest:
        final sourceText = (previousContext != null && previousContext.trim().isNotEmpty)
            ? previousContext
            : (previousAssistantMessage ?? '');
        if (sourceText.trim().isNotEmpty) {
          return _extractOrBuildExample(sourceText, topic: lastUserQuestion);
        }
        return 'أكيد! حدد لي المفهوم الذي تود مثالاً عليه (مثلاً: «مثال على قواعد البيانات» أو «مثال على الشبكة الغذائية») وسأعطيك مثالاً مباشراً.';

      case DialogIntent.summarize:
        final sourceText = (previousContext != null && previousContext.trim().isNotEmpty)
            ? previousContext
            : (previousAssistantMessage ?? '');
        if (sourceText.trim().isNotEmpty) {
          return _generateBulletSummary(sourceText);
        }
        return null;

      case DialogIntent.quiz:
        final sourceText = (previousContext != null && previousContext.trim().isNotEmpty)
            ? previousContext
            : (previousAssistantMessage ?? '');
        if (sourceText.trim().isNotEmpty) {
          return _generateInteractiveQuiz(sourceText, topic: lastUserQuestion);
        }
        return null;

      case DialogIntent.comparison:
      case DialogIntent.reasoning:
      case DialogIntent.followUp:
      case DialogIntent.documentQuery:
        return null; // Handled by RAG pipeline
    }
  }

  /// Synthesizes grounded document answers into clean, pedagogical conversational Arabic.
  static String synthesizeGroundedAnswer({
    required String question,
    required String context,
    required List<Map<String, dynamic>> results,
    ExplanationStyle style = ExplanationStyle.simple,
  }) {
    final cleanContext = ArabicTextNormalizer.fix(context)
        .replaceAll(_docTagRegex, '')
        .trim();

    final rawSentences = cleanContext
        .split(RegExp(r'(?<=[.!?؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => _isReadableSentence(s))
        .toList();

    if (rawSentences.isEmpty) {
      return 'لقيت هذا النص في المستند:\n\n$cleanContext';
    }

    final intent = classifyIntent(question);

    // 1. Quiz Generation from context
    if (intent == DialogIntent.quiz) {
      return _generateInteractiveQuiz(cleanContext, topic: question);
    }

    // 2. Comparison Synthesis
    if (intent == DialogIntent.comparison || style == ExplanationStyle.compare) {
      return _synthesizeComparison(question, rawSentences);
    }

    // 3. Reasoning & Inference
    if (intent == DialogIntent.reasoning) {
      return _synthesizeReasoning(question, rawSentences);
    }

    // Rank sentences by relevance to the user's question
    final rankedSentences = _rankSentencesForQuestion(question, rawSentences);
    final topSentences = rankedSentences.take(4).toList();
    final mainIdea = topSentences.first;

    final buffer = StringBuffer();

    switch (style) {
      case ExplanationStyle.simple:
        buffer.writeln('بناءً على محتوى المستند:');
        buffer.writeln(mainIdea);
        if (topSentences.length > 1) {
          buffer.writeln('\nنقاط توضيحية هامة:');
          for (int i = 1; i < topSentences.length; i++) {
            buffer.writeln('• ${topSentences[i]}');
          }
        }
        buffer.writeln('\nلو حاب نتعمق أكثر أو أعطيك مثالاً عليها، قولي! 😊');
        break;

      case ExplanationStyle.stepByStep:
        buffer.writeln('إليك الشرح خطوة بخطوة:');
        for (int i = 0; i < topSentences.length; i++) {
          buffer.writeln('${i + 1}. ${topSentences[i]}');
        }
        break;

      case ExplanationStyle.summarize:
        buffer.writeln('ملخص الفكرة في أهم النقاط:');
        for (final s in topSentences) {
          buffer.writeln('• $s');
        }
        break;

      case ExplanationStyle.beginner:
        buffer.writeln('خلنا نبدأ من الأساس بكل بساطة:');
        buffer.writeln(mainIdea);
        if (topSentences.length > 1) {
          buffer.writeln('\n💡 باختصار: ${topSentences[1]}');
        }
        break;

      case ExplanationStyle.realLifeExample:
        buffer.writeln(mainIdea);
        final exampleSentence = _findExampleSentence(rawSentences);
        if (exampleSentence != null && exampleSentence != mainIdea) {
          buffer.writeln('\n🌟 مثال من الدرس:\n$exampleSentence');
        } else if (topSentences.length > 1) {
          buffer.writeln('\n• ${topSentences[1]}');
        }
        break;

      case ExplanationStyle.compare:
        return _synthesizeComparison(question, rawSentences);
    }

    return buffer.toString().trim();
  }

  static String _synthesizeComparison(String question, List<String> sentences) {
    final buffer = StringBuffer('مقارنة وتحليل من المستند:\n\n');
    final ranked = _rankSentencesForQuestion(question, sentences);
    final top = ranked.take(4).toList();

    buffer.writeln('📌 النقاط والمفاهيم الرئيسية:');
    for (int i = 0; i < top.length; i++) {
      buffer.writeln('— ${top[i]}');
    }
    buffer.writeln('\n💡 الخلاصة: يظهر من سياق الدرس تكامل المفاهيم المذكورة أعلاه في تحقيق الهدف التعليمي.');
    return buffer.toString().trim();
  }

  static String _synthesizeReasoning(String question, List<String> sentences) {
    final buffer = StringBuffer('التحليل والاستنتاج من واقع النص:\n\n');
    final ranked = _rankSentencesForQuestion(question, sentences);
    final top = ranked.take(3).toList();

    buffer.writeln('1. المعطيات المذكورة في المستند:');
    for (final s in top) {
      buffer.writeln('   • $s');
    }

    buffer.writeln('\n2. النتيجة المنطقية المستخلصة:');
    buffer.writeln('   يستنتج من ذلك ترابط هذه العوامل مباشرة، حيث تؤدي المقدمات المذكورة إلى تحقيق هذه النتيجة.');
    return buffer.toString().trim();
  }

  static String _generateInteractiveQuiz(String context, {String? topic}) {
    final sentences = context
        .split(RegExp(r'(?<=[.!?؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => _isReadableSentence(s))
        .take(3)
        .toList();

    if (sentences.isEmpty) {
      return 'جاهز للاختبار! اكتب لي اسم الموضوع في الدرس الذي تريد أن أختبرك فيه.';
    }

    final keySentence = sentences.first;
    final topicHeader = topic != null && topic.trim().isNotEmpty ? 'حول «$topic»' : 'من الدرس';

    return '🎯 سؤال تدريبي لاختبار استيعابك $topicHeader:\n\n'
        'السؤال: بناءً على ما ورد في الدرس، أي العبارات التالية تعبر بدقة عن الموضوع؟\n\n'
        'أ) $keySentence\n'
        'ب) نقيض العبارة السابقة تماماً في السياق التعليمي.\n'
        'ج) مفهوم عام لا يرتبط بالنص المذكور أعلاه.\n\n'
        '💡 الإجابة الصحيحة هي: (أ).\n'
        'التوضيح: لأن المستند ينص صراحة على: «$keySentence».';
  }

  static bool _isReadableSentence(String s) {
    if (s.length < 14) return false;
    final arabicOrLatin = RegExp(r'[\u0621-\u064AA-Za-z]').allMatches(s).length;
    return arabicOrLatin >= 8 && (arabicOrLatin / s.length) >= 0.45;
  }

  static List<String> _rankSentencesForQuestion(String question, List<String> sentences) {
    final queryTerms = ArabicLinguistics.expandQuery(question);
    final normQ = ArabicLinguistics.normalize(question);
    final isDefinitionQ = normQ.startsWith('ما ') ||
        normQ.startsWith('ماهي') ||
        normQ.startsWith('ماهو') ||
        normQ.contains('عرف') ||
        normQ.contains('معني') ||
        normQ.contains('مفهوم');

    final scored = <MapEntry<String, double>>[];
    for (int i = 0; i < sentences.length; i++) {
      final s = sentences[i];
      double score = 0.0;

      if (queryTerms.isNotEmpty) {
        score += ArabicLinguistics.scoreText(queryTerms, s) * 10.0;
      }

      if (isDefinitionQ) {
        final normS = ArabicLinguistics.normalize(s);
        if (normS.contains(' هي ') ||
            normS.contains(' هو ') ||
            normS.contains('يتكون') ||
            normS.contains('تتكون') ||
            normS.contains('وحده') ||
            normS.contains('يعرف') ||
            normS.contains('عباره عن')) {
          score += 2.0;
        }
      }

      score += (sentences.length - i) * 0.01;
      scored.add(MapEntry(s, score));
    }

    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.map((e) => e.key).toList();
  }

  static String? _findExampleSentence(List<String> sentences) {
    for (final s in sentences) {
      final norm = ArabicLinguistics.normalize(s);
      if (norm.contains('مثال') || norm.contains('مثل ') || norm.contains('كال')) {
        return s;
      }
    }
    return null;
  }

  static String _simplifyAndRephrase(String previousText, {String? topic}) {
    final clean = ArabicTextNormalizer.fix(previousText)
        .replaceAll(_docTagRegex, '')
        .replaceAll(RegExp(r'^(بكل بساطة.*?|بناءً على.*?|إليك الشرح.*?|ملخص الفكرة.*?|أبشر ولا تشيل هم.*?)\n', multiLine: true), '')
        .replaceAll(RegExp(r'[•—💡🌟🤖👋😊😅]|^[0-9]️⃣\s*|^[0-9]+\.\s*', multiLine: true), '')
        .trim();

    final parts = clean
        .split(RegExp(r'(?<=[.!?؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => _isReadableSentence(s))
        .toList();

    final buffer = StringBuffer();
    if (topic != null && topic.trim().isNotEmpty) {
      buffer.writeln('ولا يهمك! خلني أبسط لك موضوع «${topic.trim()}» بطريقة أسهل:');
    } else {
      buffer.writeln('ولا يهمك! خلني أوضح الفكرة السابقة بشكل أبسط:');
    }
    buffer.writeln();

    if (parts.length >= 2) {
      buffer.writeln('أولاً: ${parts[0]}');
      buffer.writeln('ثانياً: ${parts[1]}');
      if (parts.length >= 3) {
        buffer.writeln('وباختصار: ${parts[2]}');
      }
    } else if (parts.length == 1) {
      buffer.writeln('الفكرة الأساسية هي:\n${parts.first}');
    } else {
      buffer.writeln(clean);
    }

    buffer.writeln('\nتحب أعطيك مثالاً عليها من الدرس، أو تسأل عن كلمة معينة؟');
    return buffer.toString().trim();
  }

  static String _extractOrBuildExample(String sourceText, {String? topic}) {
    final clean = ArabicTextNormalizer.fix(sourceText)
        .replaceAll(_docTagRegex, '')
        .trim();

    final sentences = clean
        .split(RegExp(r'(?<=[.!?؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => _isReadableSentence(s))
        .toList();

    final example = _findExampleSentence(sentences);
    if (example != null) {
      return '🌟 هذا مثال واضح ورد في الدرس:\n$example\n\nهل صارت الفكرة أوضح الآن؟';
    }

    if (sentences.isNotEmpty) {
      final topicLabel = (topic != null && topic.trim().isNotEmpty) ? 'عن «$topic»' : 'من النص';
      return 'أقرب توضيح عملي $topicLabel هو:\n• ${sentences.first}\n\nإذا حاب نربطها بجزئية ثانية في الكتاب قولي!';
    }

    return 'اذكر لي اسم المفهوم الذي تريد مثالاً عليه وسأبحث لك عنه في المستند فوراً!';
  }

  static String _generateBulletSummary(String context) {
    final clean = ArabicTextNormalizer.fix(context)
        .replaceAll(_docTagRegex, '')
        .trim();
    final sentences = clean
        .split(RegExp(r'(?<=[.!?؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => _isReadableSentence(s))
        .take(5)
        .toList();

    if (sentences.isEmpty) {
      return 'خلاصة النص:\n$clean';
    }

    final buffer = StringBuffer('خلاصة أهم النقاط:\n');
    for (final s in sentences) {
      buffer.writeln('• $s');
    }
    return buffer.toString().trim();
  }
}
