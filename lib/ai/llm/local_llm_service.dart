import '../../core/utils/arabic_text_normalizer.dart';
import '../../domain/contracts/contracts.dart';
import '../../domain/entities/document_entity.dart';
import '../rag/conversation_context_manager.dart';
import 'model_catalog.dart';
import 'model_manager_service.dart';
import 'offline_dialogue_engine.dart';
import 'on_device_llm_runtime.dart';
import 'response_guardrail.dart';

class LocalLLMService implements LLMServiceContract {
  final ModelManagerService _modelManager;
  final OnDeviceInferenceAdapter _adapter;
  bool _initialized = false;
  LocalModelSpec? _activeSpec;

  LocalLLMService({
    ModelManagerService? modelManager,
    OnDeviceInferenceAdapter? adapter,
  })  : _modelManager = modelManager ?? ModelManagerService(),
        _adapter = adapter ?? LlamadartInferenceAdapter();

  ModelManagerService get modelManager => _modelManager;
  bool get isModelLoaded => _adapter.isLoaded;
  LocalModelSpec? get activeSpec => _activeSpec;

  @override
  Future<void> initialize() async {
    _initialized = true;
    _activeSpec = await _modelManager.resolveReadyModel();
  }

  @override
  Future<bool> isReady() async => _initialized;

  /// Checks whether an on-device GGUF model is downloaded and/or currently loaded.
  Future<Map<String, dynamic>> checkRuntimeStatus() async {
    _activeSpec = await _modelManager.resolveReadyModel();
    final spec = _activeSpec;
    return {
      'hasModel': spec != null,
      'isLoaded': _adapter.isLoaded,
      'modelId': spec?.id,
      'modelName': spec?.displayName,
    };
  }

  /// Explicitly loads the requested (or active) GGUF model into memory, unloading any previous one.
  Future<bool> ensureModelLoaded({String? modelId, LocalModelSpec? overrideSpec}) async {
    LocalModelSpec? spec = overrideSpec;
    if (spec == null && modelId != null) {
      final candidate = ModelCatalog.findById(modelId);
      if (candidate != null && await _modelManager.isModelDownloaded(candidate)) {
        spec = candidate;
      }
    }
    spec ??= await _modelManager.resolveReadyModel();
    if (spec == null) {
      _activeSpec = null;
      return false;
    }

    if (_adapter.isLoaded && _adapter.loadedModelId == spec.id) {
      _activeSpec = spec;
      return true;
    }

    final filePath = await _modelManager.getModelFilePath(spec);
    final caps = await ModelCatalog.detectCapabilities();
    await _adapter.loadModel(spec, filePath, threads: caps.recommendedThreads);
    _activeSpec = spec;
    return true;
  }

  Future<void> cancelGeneration() async {
    await _adapter.cancelGeneration();
  }

  /// Releases native GGUF memory when switching models or freeing RAM.
  Future<void> releaseResources() async {
    await _adapter.unload();
  }

  @override
  Future<String> generate({
    required String prompt,
    ExplanationStyle style = ExplanationStyle.simple,
    List<Map<String, String>>? chatHistory,
    String? question,
    String? contextText,
    ResponseMode responseMode = ResponseMode.general,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    String? modelId,
  }) async {
    final res = await generateWithMetadata(
      prompt: prompt,
      style: style,
      chatHistory: chatHistory,
      question: question,
      contextText: contextText,
      responseMode: responseMode,
      conversationSummary: conversationSummary,
      activeTopic: activeTopic,
      followUpHint: followUpHint,
      documentDigest: documentDigest,
      modelId: modelId,
    );
    return res.text;
  }

  /// Streams incremental text tokens when a local GGUF model is loaded,
  /// emitting a final [LLMGenerationResult] event at completion.
  Stream<({String? delta, LLMGenerationResult? finalResult})> generateStreamWithMetadata({
    required String prompt,
    ExplanationStyle style = ExplanationStyle.simple,
    List<Map<String, String>>? chatHistory,
    List<Map<String, String>>? olderHistory,
    String? question,
    String? contextText,
    ResponseMode responseMode = ResponseMode.general,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    String? modelId,
    Set<int> allowedPageNumbers = const {},
  }) async* {
    final resolvedQuestion = (question != null && question.trim().isNotEmpty)
        ? question.trim()
        : _extractQuestion(prompt);
    final resolvedContext = (contextText != null && contextText.trim().isNotEmpty)
        ? ArabicTextNormalizer.fix(contextText)
        : _extractContext(prompt);

    String? errorReason;

    try {
      final loaded = await ensureModelLoaded(modelId: modelId);
      if (loaded && _activeSpec != null) {
        final spec = _activeSpec!;
        final maxTokens = spec.defaultMaxNewTokens;

        final messages = _buildChatMessages(
          question: resolvedQuestion.isNotEmpty ? resolvedQuestion : prompt,
          context: resolvedContext,
          chatHistory: chatHistory,
          olderHistory: olderHistory,
          style: style,
          responseMode: responseMode,
          conversationSummary: conversationSummary,
          activeTopic: activeTopic,
          followUpHint: followUpHint,
          documentDigest: documentDigest,
          contextWindowTokens: spec.contextTokens,
          reservedOutputTokens: maxTokens,
          supportsSystemRole: spec.supportsSystemRole,
        );

        final isGrounded = resolvedContext.isNotEmpty && responseMode == ResponseMode.documentGrounded;
        final buffer = StringBuffer();
        await for (final piece in _adapter.generateChatStream(
          messages: messages,
          maxTokens: maxTokens,
          temperature: isGrounded ? 0.15 : 0.45,
        )) {
          buffer.write(piece);
          yield (delta: piece, finalResult: null);
        }

        final cleaned = _cleanGeneratedPrefixes(buffer.toString());
        if (cleaned.isNotEmpty) {
          final guarded = ResponseGuardrail.sanitize(
            text: _formatStyle(cleaned, style),
            allowedPageNumbers: allowedPageNumbers,
            responseMode: responseMode,
          );
          yield (
            delta: null,
            finalResult: LLMGenerationResult(
              text: guarded,
              usedRealLlm: true,
              runtimeLabel: spec.shortLabel,
              modelId: spec.id,
            ),
          );
          return;
        }
        if (_adapter.wasCancelled) {
          yield (
            delta: null,
            finalResult: LLMGenerationResult(
              text: 'تم إيقاف التوليد.',
              usedRealLlm: true,
              runtimeLabel: spec.shortLabel,
              modelId: spec.id,
            ),
          );
          return;
        }
        errorReason = 'أعاد النموذج المحلي استجابة فارغة.';
      } else {
        errorReason = 'لم يتم تنزيل نموذج محلي بعد.';
      }
    } catch (e) {
      errorReason = 'تعذر تشغيل النموذج المحلي على الجهاز: $e';
    }

    final fallbackText = _synthesizeOfflineAnswer(
      question: resolvedQuestion.isNotEmpty ? resolvedQuestion : prompt,
      context: resolvedContext,
      style: style,
      responseMode: responseMode,
      activeTopic: activeTopic,
    );
    yield (
      delta: null,
      finalResult: LLMGenerationResult(
        text: fallbackText,
        usedRealLlm: false,
        runtimeLabel: 'الوضع الاحتياطي (بدون نموذج محلي)',
        errorReason: errorReason,
      ),
    );
  }

  @override
  Future<LLMGenerationResult> generateWithMetadata({
    required String prompt,
    ExplanationStyle style = ExplanationStyle.simple,
    List<Map<String, String>>? chatHistory,
    List<Map<String, String>>? olderHistory,
    String? question,
    String? contextText,
    ResponseMode responseMode = ResponseMode.general,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    String? modelId,
    Set<int> allowedPageNumbers = const {},
  }) async {
    LLMGenerationResult? finalResult;
    await for (final event in generateStreamWithMetadata(
      prompt: prompt,
      style: style,
      chatHistory: chatHistory,
      olderHistory: olderHistory,
      question: question,
      contextText: contextText,
      responseMode: responseMode,
      conversationSummary: conversationSummary,
      activeTopic: activeTopic,
      followUpHint: followUpHint,
      documentDigest: documentDigest,
      modelId: modelId,
      allowedPageNumbers: allowedPageNumbers,
    )) {
      if (event.finalResult != null) {
        finalResult = event.finalResult;
      }
    }
    return finalResult!;
  }

  String _modeSystemRule(ResponseMode mode) {
    switch (mode) {
      case ResponseMode.general:
        return '3. تحاور بشكل طبيعي وواضح وأجب من معرفتك العامة. إذا لم تكن متأكداً من معلومة أو لم تعرف الإجابة، فقل بوضوح إنك لا تعرف ولا تختلق حقائق أو مصادر.';
      case ResponseMode.documentGrounded:
        return '3. اعتمد على الحقائق الواردة في السياق المرفق واستشهد برقم الصفحة الظاهر فقط بصيغة [صفحة X]. لا تختلق أرقام صفحات غير موجودة، ولا تنسب أي معلومة خارجية إلى المستند. إذا كان السياق ناقصاً، أضف توضيحاً مكملاً في فقرة منفصلة مع بيان أنه معرفة عامة.';
      case ResponseMode.hybrid:
        return '3. افصل بوضوح بين ما ورد في المستند المرفق (مع ذكر [صفحة X] الظاهرة فقط دون اختلاق) وبين الشرح أو المثال الإضافي من معرفتك العامة.';
      case ResponseMode.notFoundInDocument:
        return '3. أشر بإيجاز إلى أن النص المرفق لا يغطي هذه النقطة تحديداً، ثم قدّم إجابة مفيدة من معرفتك العامة، واعترف بوضوح إذا لم تكن متأكداً.';
    }
  }

  List<Map<String, String>> _buildChatMessages({
    required String question,
    required String context,
    List<Map<String, String>>? chatHistory,
    List<Map<String, String>>? olderHistory,
    required ExplanationStyle style,
    required ResponseMode responseMode,
    String? conversationSummary,
    String? activeTopic,
    String? followUpHint,
    String? documentDigest,
    int contextWindowTokens = 2048,
    int reservedOutputTokens = 280,
    bool supportsSystemRole = true,
  }) {
    final sysBuffer = StringBuffer('''أنت «سديد» (Sadid)، مساعد ذكاء اصطناعي عام ومرشد دراسي يعمل محلياً على الجهاز.
قواعدك الأساسية:
1. أجب بلغة عربية سليمة وواضحة ومباشرة (أو بالإنجليزية إذا سألك المستخدم بالإنجليزية)، وافهم اللهجات العربية.
2. لا تكرر الترحيب أو التعريف بنفسك في كل رسالة، وأجب مباشرة على طلب المستخدم.
${_modeSystemRule(responseMode)}''');

    final int inputBudget = (contextWindowTokens - reservedOutputTokens - 90).clamp(512, 3600);

    if (activeTopic != null && activeTopic.trim().isNotEmpty) {
      sysBuffer.write('\nالموضوع الجاري: ${activeTopic.trim()}');
    }

    final hintLine = (followUpHint != null && followUpHint.trim().isNotEmpty)
        ? '\nتوضيح المرجع: ${followUpHint.trim()}'
        : '';
    final int questionTokens = ConversationContextManager.estimateTokens(question) + 40;
    int remainingBudget = (inputBudget - ConversationContextManager.estimateTokens(sysBuffer.toString()) - questionTokens)
        .clamp(140, inputBudget);

    if (documentDigest != null && documentDigest.trim().isNotEmpty && remainingBudget > 180) {
      final digestText = ConversationContextManager.fitTextToTokenBudget(
        documentDigest.trim(),
        (remainingBudget * 0.16).round().clamp(60, 150),
      );
      if (digestText.isNotEmpty) {
        sysBuffer.write('\n\nالملفات المرتبطة بهذه المحادثة:\n$digestText');
        remainingBudget -= ConversationContextManager.estimateTokens(digestText);
      }
    }

    if (conversationSummary != null && conversationSummary.trim().isNotEmpty && remainingBudget > 150) {
      final summaryText = ConversationContextManager.fitTextToTokenBudget(
        conversationSummary.trim(),
        (remainingBudget * 0.20).round().clamp(60, 170),
      );
      if (summaryText.isNotEmpty) {
        sysBuffer.write('\nملخص ما سبق: $summaryText');
        remainingBudget -= ConversationContextManager.estimateTokens(summaryText);
      }
    }

    final systemText = sysBuffer.toString();
    final messages = <Map<String, String>>[
      if (supportsSystemRole) {'role': 'system', 'content': systemText},
    ];

    // Balance budget: up to 55% for retrieved document context, leaving >=45% for older + recent turns.
    String fittedContext = '';
    if (context.trim().isNotEmpty) {
      final contextBudget = (remainingBudget * 0.55).round().clamp(160, remainingBudget);
      fittedContext = ConversationContextManager.fitTextToTokenBudget(context.trim(), contextBudget);
      remainingBudget -= ConversationContextManager.estimateTokens(fittedContext);
    }

    // 1. Fit recent conversation turns (up to 6) using up to 75% of remaining history budget
    final selectedRecent = <Map<String, String>>[];
    final seenContents = <String>{};
    if (chatHistory != null && chatHistory.isNotEmpty && remainingBudget > 40) {
      final recentBudget = (olderHistory != null && olderHistory.isNotEmpty)
          ? (remainingBudget * 0.75).round().clamp(80, remainingBudget)
          : remainingBudget;
      int usedRecent = 0;
      final start = chatHistory.length > 6 ? chatHistory.length - 6 : 0;
      for (int i = chatHistory.length - 1; i >= start; i--) {
        final turn = chatHistory[i];
        final role = turn['role'] ?? 'user';
        final content = (turn['content'] ?? '').trim();
        if ((role == 'user' || role == 'assistant') && content.isNotEmpty) {
          final tCost = ConversationContextManager.estimateTokens(content);
          if (usedRecent + tCost <= recentBudget) {
            selectedRecent.add({'role': role, 'content': content});
            seenContents.add('$role:$content');
            usedRecent += tCost;
          } else if (selectedRecent.isEmpty && recentBudget > 50) {
            final clipped = ConversationContextManager.fitTextToTokenBudget(content, recentBudget);
            selectedRecent.add({'role': role, 'content': clipped});
            seenContents.add('$role:$clipped');
            usedRecent = recentBudget;
            break;
          } else {
            break;
          }
        }
      }
      remainingBudget = (remainingBudget - usedRecent).clamp(0, remainingBudget);
    }

    // 2. Fit retrieved older relevant turns BEFORE recent turns, in chronological order, deduplicated.
    if (olderHistory != null && olderHistory.isNotEmpty && remainingBudget > 35) {
      for (final turn in olderHistory) {
        final role = turn['role'] ?? 'user';
        final content = (turn['content'] ?? '').trim();
        if ((role != 'user' && role != 'assistant') || content.isEmpty) continue;
        if (seenContents.contains('$role:$content')) continue;
        final tCost = ConversationContextManager.estimateTokens(content);
        if (tCost <= remainingBudget) {
          messages.add({'role': role, 'content': content});
          seenContents.add('$role:$content');
          remainingBudget -= tCost;
        }
      }
    }

    messages.addAll(selectedRecent.reversed);

    String userContent;
    if (fittedContext.isNotEmpty) {
      final modeInstruction = responseMode == ResponseMode.hybrid
          ? 'أجب بوضوح مع الفصل بين:\n1. ما ورد في المستند (مع رقم الصفحة).\n2. التوضيح أو المثال الإضافي من معرفتك العامة.'
          : 'اعتمد على الحقائق الواردة في السياق أعلاه مع ذكر رقم الصفحة، وإذا لزم الأمر أضف توضيحاً مكملاً من معرفتك العامة دون نسبته للمستند.';
      userContent =
          'السياق المرجعي:\n"""\n$fittedContext\n"""\n\nسؤال الطالب: ${question.trim()}$hintLine\nتوجيه الأسلوب: ${style.promptInstruction}\n$modeInstruction';
    } else if (responseMode == ResponseMode.notFoundInDocument) {
      userContent =
          'سؤال الطالب: ${question.trim()}$hintLine\nملاحظة: لم يُعثر على نص مطابق مباشرة في المستند المرفق. أشر إلى ذلك بإيجاز ثم قدّم إجابة وافية ومفيدة من معرفتك العامة.';
    } else {
      userContent = '${question.trim()}$hintLine';
    }

    messages.add({'role': 'user', 'content': userContent});

    // Gemma 2's Jinja template rejects role == 'system'; fold system instructions into first user turn.
    if (!supportsSystemRole && systemText.trim().isNotEmpty) {
      final firstUserIdx = messages.indexWhere((m) => m['role'] == 'user');
      if (firstUserIdx != -1) {
        messages[firstUserIdx] = {
          'role': 'user',
          'content': '$systemText\n\n---\n${messages[firstUserIdx]['content']}',
        };
      }
    }

    return messages;
  }

  String _cleanGeneratedPrefixes(String raw) {
    var out = raw.trim();
    for (final prefix in const ['الجواب:', 'الإجابة:', 'Answer:', 'المساعد:', 'سديد:']) {
      if (out.startsWith(prefix)) {
        out = out.substring(prefix.length).trim();
      }
    }
    return out;
  }

  String _extractQuestion(String prompt) {
    final questionMatch = RegExp(
      r'(?:Question|سؤال الطالب):\s*\n?(.*?)(?=\n\n(?:Answer|الإجابة):|$)',
      dotAll: true,
    ).firstMatch(prompt);
    return questionMatch != null ? questionMatch.group(1)?.trim() ?? '' : '';
  }

  String _extractContext(String prompt) {
    final contextMatch = RegExp(
      r'(?:Context|السياق):\s*\n?(.*?)(?=\n\n(?:Question|سؤال الطالب):|$)',
      dotAll: true,
    ).firstMatch(prompt);
    final rawContext = contextMatch != null ? contextMatch.group(1) ?? '' : '';
    return ArabicTextNormalizer.fix(rawContext);
  }

  String _synthesizeOfflineAnswer({
    required String question,
    required String context,
    required ExplanationStyle style,
    ResponseMode responseMode = ResponseMode.general,
    String? activeTopic,
  }) {
    if (responseMode == ResponseMode.notFoundInDocument) {
      return 'لم أجد في المستند المرفق معلومة صريحة تجيب عن «$question».\n\nيمكنك تحديد الصفحة أو إعادة صياغة السؤال.';
    }

    if (context.trim().isEmpty) {
      final conversational = OfflineDialogueEngine.handleConversational(
        question,
        lastUserQuestion: activeTopic,
        style: style,
      );
      if (conversational != null) return conversational;

      return 'لم يتم تحميل النموذج اللغوي المحلي بعد (Qwen GGUF). يمكنك تنزيله من مدير النماذج في الأعلى للمحادثة الحرة والاستنتاج الذكي، أو طرح أسئلة مباشرة من ملفات الـ PDF المرفوعة.';
    }

    return OfflineDialogueEngine.synthesizeGroundedAnswer(
      question: question,
      context: context,
      results: const [],
      style: style,
    );
  }

  String _formatStyle(String baseAnswer, ExplanationStyle style) {
    final clean = baseAnswer.trim();
    switch (style) {
      case ExplanationStyle.simple:
      case ExplanationStyle.compare:
        return clean;
      case ExplanationStyle.beginner:
        if (clean.contains('💡')) return clean;
        return 'شرح مبسط للمبتدئين:\n$clean';
      case ExplanationStyle.realLifeExample:
        return clean;
      case ExplanationStyle.stepByStep:
        if (clean.contains('1.') || clean.contains('أولاً:')) return clean;
        final parts = clean
            .split(RegExp(r'\n+|(?<=[.؟!])\s+'))
            .map((p) => p.trim())
            .where((p) => p.length > 15)
            .toList();
        if (parts.length >= 2) {
          final buffer = StringBuffer('الشرح خطوة بخطوة:\n');
          for (int i = 0; i < parts.length; i++) {
            buffer.writeln('${i + 1}. ${parts[i]}');
          }
          return buffer.toString().trim();
        }
        return clean;
      case ExplanationStyle.summarize:
        return clean;
    }
  }
}
