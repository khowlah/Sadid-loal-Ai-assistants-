import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../ai/llm/local_llm_service.dart';
import '../../ai/llm/model_catalog.dart';
import '../../ai/rag/document_processing_service.dart';
import '../../ai/rag/rag_service.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../data/repositories/conversation_repository.dart';
import '../../data/repositories/document_repository.dart';
import '../../domain/entities/conversation_entity.dart';
import '../../domain/entities/document_entity.dart';
import '../settings/settings_sheet.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_logo.dart';
import '../shared/widgets/sadeed_markdown_view.dart';
import 'model_manager_sheet.dart';

class AssistantScreen extends StatefulWidget {
  final Locale currentLocale;
  final ValueChanged<Locale>? onLocaleChanged;

  const AssistantScreen({
    super.key,
    this.currentLocale = const Locale('ar'),
    this.onLocaleChanged,
  });

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final ConversationRepository _convRepo = ConversationRepository();
  final DocumentRepository _docRepo = DocumentRepository();
  final DocumentProcessingService _processingService = DocumentProcessingService();
  final LocalLLMService _llmService = LocalLLMService();
  late final RAGService _ragService = RAGService(llmService: _llmService);

  bool _llmConnected = false;
  String? _llmModelName;
  String? _selectedModelId;
  List<LocalModelSpec> _installedModels = [];

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Uuid _uuid = const Uuid();

  List<ConversationEntity> _allConversations = [];
  ConversationEntity? _currentConversation;
  List<MessageEntity> _messages = [];
  List<DocumentEntity> _documents = [];

  static const String _allDocsSentinel = '__ALL_DOCS__';
  String? _selectedDocumentId;
  ExplanationStyle _selectedStyle = ExplanationStyle.simple;

  bool _isLoading = false;
  String _streamingText = '';
  StreamSubscription<RagStreamEvent>? _streamSub;
  bool _isAttachingFile = false;
  String? _attachStatusText;
  double _attachProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _initAssistant();
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  TextDirection _detectTextDirection(String text) {
    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
    return hasArabic ? TextDirection.rtl : TextDirection.ltr;
  }

  Future<void> _initAssistant() async {
    try {
      final docs = await _docRepo.getAllDocuments();
      final convs = await _convRepo.getAllConversations();

      ConversationEntity activeConv;
      if (convs.isNotEmpty) {
        activeConv = convs.first;
      } else {
        activeConv = ConversationEntity(
          id: _uuid.v4(),
          title: 'محادثة دراسية جديدة',
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        );
        await _convRepo.createConversation(activeConv);
        convs.add(activeConv);
      }

      final messages = await _convRepo.getMessagesForConversation(activeConv.id);
      final linkedDocIds =
          await _convRepo.getDocumentIdsForConversation(activeConv.id);
      final health = await _llmService.checkRuntimeStatus();
      final statuses = await _llmService.modelManager.listModelStatuses();
      final installed =
          statuses.where((s) => s.isDownloaded).map((s) => s.spec).toList();

      if (mounted) {
        setState(() {
          _documents = docs
              .where((d) => d.processingStatus == ProcessingStatus.completed)
              .toList();
          _allConversations = convs;
          _currentConversation = activeConv;
          _messages = messages;
          _selectedDocumentId =
              linkedDocIds.isNotEmpty ? linkedDocIds.first : null;
          _installedModels = installed;
          _llmConnected = health['hasModel'] == true;
          _llmModelName = health['modelName']?.toString();
          _selectedModelId = health['modelId']?.toString() ??
              (installed.isNotEmpty ? installed.first.id : null);
        });
      }
    } catch (_) {
      // Keep clean empty chat state if initialization fails in test/isolated env
    }
  }

  Future<void> _refreshLlmStatus() async {
    final health = await _llmService.checkRuntimeStatus();
    final statuses = await _llmService.modelManager.listModelStatuses();
    final installed =
        statuses.where((s) => s.isDownloaded).map((s) => s.spec).toList();
    if (mounted) {
      setState(() {
        _installedModels = installed;
        _llmConnected = health['hasModel'] == true;
        _llmModelName = health['modelName']?.toString();
        if (_selectedModelId == null ||
            !installed.any((m) => m.id == _selectedModelId)) {
          _selectedModelId = health['modelId']?.toString() ??
              (installed.isNotEmpty ? installed.first.id : null);
        }
      });
    }
  }

  Future<void> _showLlmServerDialog() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ModelManagerSheet(
        llmService: _llmService,
        onStatusChanged: _refreshLlmStatus,
      ),
    );
    await _refreshLlmStatus();
  }

  Future<void> _switchConversation(ConversationEntity conv) async {
    final messages = await _convRepo.getMessagesForConversation(conv.id);
    final linkedDocIds =
        await _convRepo.getDocumentIdsForConversation(conv.id);

    if (mounted) {
      setState(() {
        _currentConversation = conv;
        _messages = messages;
        _selectedDocumentId =
            linkedDocIds.isNotEmpty ? linkedDocIds.first : null;
      });
      _scrollToBottom();
    }
  }

  Future<void> _createNewConversation() async {
    final newConv = ConversationEntity(
      id: _uuid.v4(),
      title: 'محادثة جديدة ${_allConversations.length + 1}',
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );

    await _convRepo.createConversation(newConv);
    final convs = await _convRepo.getAllConversations();

    if (mounted) {
      setState(() {
        _allConversations = convs;
        _currentConversation = newConv;
        _messages = [];
        _selectedDocumentId = null;
      });
    }
  }

  Future<void> _deleteConversation(ConversationEntity conv) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المحادثة'),
        content: Text(
          'هل أنت متأكد من رغبتك في حذف "${ArabicTextNormalizer.fix(conv.title)}"؟ سيتم حذف كافة الرسائل المرتبطة بها.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SadeedColors.errorCrimson,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    await _convRepo.deleteConversation(conv.id);
    final convs = await _convRepo.getAllConversations();

    if (mounted) {
      if (convs.isEmpty) {
        await _createNewConversation();
      } else {
        setState(() {
          _allConversations = convs;
          if (_currentConversation?.id == conv.id) {
            _currentConversation = convs.first;
          }
        });
        if (_currentConversation != null) {
          await _switchConversation(_currentConversation!);
        }
      }
    }
  }

  Future<void> _renameConversation(ConversationEntity conv) async {
    final controller =
        TextEditingController(text: ArabicTextNormalizer.fix(conv.title));
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل اسم المحادثة'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اسم المحادثة'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    if (newTitle == null || newTitle.isEmpty || newTitle == conv.title) return;

    await _convRepo.updateConversationTitle(conv.id, newTitle);
    final convs = await _convRepo.getAllConversations();

    if (mounted) {
      setState(() {
        _allConversations = convs;
        if (_currentConversation?.id == conv.id) {
          _currentConversation = convs.firstWhere((c) => c.id == conv.id);
        }
      });
    }
  }

  Future<void> _pickAndAttachFile() async {
    if (_currentConversation == null || _isAttachingFile) return;

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (result == null || result.files.single.path == null) return;

      setState(() {
        _isAttachingFile = true;
        _attachProgress = 0.1;
        _attachStatusText = 'جارٍ حفظ الملف في جهازك...';
      });

      final pickedFile = File(result.files.single.path!);
      final doc = await _processingService.importDocument(pickedFile);

      await _processingService.processDocument(
        doc.id,
        onProgress: (prog, stat) {
          if (mounted) {
            setState(() {
              _attachProgress = prog;
              _attachStatusText = stat;
            });
          }
        },
      );

      await _convRepo.linkDocumentToConversation(_currentConversation!.id, doc.id);

      final docs = await _docRepo.getAllDocuments();
      final completedDocs = docs
          .where((d) => d.processingStatus == ProcessingStatus.completed)
          .toList();

      final cleanDocTitle = ArabicTextNormalizer.fix(doc.title);
      if (_currentConversation!.title.startsWith('محادثة جديدة') ||
          _currentConversation!.title == 'محادثة دراسية جديدة') {
        final autoTitle = 'محادثة: $cleanDocTitle';
        await _convRepo.updateConversationTitle(
          _currentConversation!.id,
          autoTitle,
        );
      }
      final convs = await _convRepo.getAllConversations();

      if (mounted) {
        setState(() {
          _documents = completedDocs;
          _allConversations = convs;
          _selectedDocumentId = doc.id;
          if (_currentConversation != null) {
            _currentConversation = convs.firstWhere(
              (c) => c.id == _currentConversation!.id,
              orElse: () => _currentConversation!,
            );
          }
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم إرفاق ملف "$cleanDocTitle" بنجاح! يمكنك سؤالي عنه الآن.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء إرفاق الملف: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAttachingFile = false;
          _attachStatusText = null;
        });
      }
    }
  }

  Future<void> _stopGeneration() async {
    await _ragService.cancelGeneration();
  }

  Future<void> _sendMessage() async {
    final question = _textController.text.trim();
    if (question.isEmpty || _currentConversation == null || _isLoading) return;

    _textController.clear();
    setState(() {
      _isLoading = true;
      _streamingText = '';
    });

    try {
      final useAllDocs = _selectedDocumentId == _allDocsSentinel;
      final List<String>? docIds = (!useAllDocs && _selectedDocumentId != null)
          ? [_selectedDocumentId!]
          : null;

      await for (final event in _ragService.askQuestionStream(
        conversationId: _currentConversation!.id,
        question: question,
        documentIds: docIds,
        includeAllLibraryDocs: useAllDocs,
        modelId: _selectedModelId,
        style: _selectedStyle,
      )) {
        if (!mounted) break;
        if (event.partialText != null) {
          setState(() {
            _streamingText = event.partialText!;
          });
          _scrollToBottom();
        }
      }

      final updatedMessages =
          await _convRepo.getMessagesForConversation(_currentConversation!.id);
      final convs = await _convRepo.getAllConversations();

      if (mounted) {
        setState(() {
          _messages = updatedMessages;
          _allConversations = convs;
          _llmConnected = _llmService.activeSpec != null;
          _llmModelName = _llmService.activeSpec?.displayName;
          _isLoading = false;
          _streamingText = '';
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _streamingText = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء الإجابة: $e')),
        );
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final currentTitle =
        _currentConversation?.title ?? s.t('المساعد الدراسي', 'Study Assistant');

    return Scaffold(
      drawer: _buildSidebarDrawer(s),
      appBar: AppBar(
        titleSpacing: 6,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ArabicTextNormalizer.fix(currentTitle),
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: SadeedColors.charcoal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            InkWell(
              onTap: _showLlmServerDialog,
              borderRadius: BorderRadius.circular(SadeedRadii.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _llmConnected
                      ? SadeedColors.softSage
                      : SadeedColors.champagneGoldTint,
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  border: Border.all(
                    color: _llmConnected
                        ? SadeedColors.sageBorder
                        : SadeedColors.goldBorder,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _llmConnected
                            ? SadeedColors.successGreen
                            : SadeedColors.champagneGoldDark,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        _llmConnected
                            ? '${_llmModelName ?? s.t("النموذج المحلي", "Local Model")} • ${s.t("أوفلاين", "Offline")}'
                            : s.t(
                                'وضع احتياطي — اضغط لتنزيل نموذج',
                                'Fallback mode — tap to manage models',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _llmConnected
                              ? SadeedColors.deepForestGreen
                              : SadeedColors.champagneGoldDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: s.t('محادثة جديدة', 'New conversation'),
            icon: const Icon(Icons.add_comment_outlined, size: 21),
            onPressed: _createNewConversation,
          ),
          IconButton(
            tooltip: s.settings,
            icon: const Icon(Icons.tune_rounded, size: 21),
            onPressed: () => SettingsSheet.show(
              context,
              currentLocale: widget.currentLocale,
              onLocaleChanged: widget.onLocaleChanged,
              onModelStatusChanged: _refreshLlmStatus,
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: SadeedColors.hairlineBorder),
        ),
      ),
      body: Column(
        children: [
          _buildFilterBar(s),
          Expanded(
            child: _messages.isEmpty && !_isLoading
                ? _buildEmptyChatState(s)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    itemCount: _messages.length + (_isLoading ? 1 : 0),
                    itemBuilder: (ctx, idx) {
                      if (idx == _messages.length && _isLoading) {
                        return _buildThinkingBubble(s);
                      }
                      return _buildMessageBubble(_messages[idx], s);
                    },
                  ),
          ),
          _buildMessageInputField(s),
        ],
      ),
    );
  }

  Widget _buildSidebarDrawer(SadeedStrings s) {
    return Drawer(
      backgroundColor: SadeedColors.warmIvory,
      child: SafeArea(
        child: Column(
          children: [
            // Clean Editorial Drawer Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              decoration: const BoxDecoration(
                color: SadeedColors.purePaper,
                border: Border(
                  bottom: BorderSide(color: SadeedColors.hairlineBorder),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SadeedLogo(size: 42, borderRadius: 11),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.brandShort,
                              style: const TextStyle(
                                color: SadeedColors.deepForestGreen,
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                            Text(
                              s.t(
                                'مساعدك الدراسي الأوفلاين',
                                'Offline Study Assistant',
                              ),
                              style: const TextStyle(
                                color: SadeedColors.charcoalTertiary,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: Text(s.t('محادثة جديدة', 'New Conversation')),
                    onPressed: () {
                      Navigator.pop(context);
                      _createNewConversation();
                    },
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 16,
                    color: SadeedColors.charcoalTertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.t(
                        'سجل المحادثات (${_allConversations.length})',
                        'Conversation History (${_allConversations.length})',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: SadeedColors.charcoalSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: _allConversations.isEmpty
                  ? Center(
                      child: Text(
                        s.t('لا توجد محادثات سابقة', 'No previous chats'),
                        style: const TextStyle(
                          color: SadeedColors.charcoalTertiary,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      itemCount: _allConversations.length,
                      itemBuilder: (ctx, idx) {
                        final conv = _allConversations[idx];
                        final isSelected = conv.id == _currentConversation?.id;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? SadeedColors.softSage
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(SadeedRadii.md),
                            border: isSelected
                                ? Border.all(color: SadeedColors.sageBorder)
                                : null,
                          ),
                          child: ListTile(
                            dense: true,
                            contentPadding: const EdgeInsetsDirectional.only(
                              start: 12,
                              end: 4,
                            ),
                            leading: Icon(
                              isSelected
                                  ? Icons.chat_bubble_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              color: isSelected
                                  ? SadeedColors.deepForestGreen
                                  : SadeedColors.charcoalTertiary,
                              size: 17,
                            ),
                            title: Text(
                              ArabicTextNormalizer.fix(conv.title),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? SadeedColors.deepForestGreen
                                    : SadeedColors.charcoal,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: PopupMenuButton<String>(
                              icon: const Icon(
                                Icons.more_vert_rounded,
                                size: 17,
                                color: SadeedColors.charcoalTertiary,
                              ),
                              onSelected: (val) {
                                if (val == 'rename') {
                                  _renameConversation(conv);
                                } else if (val == 'delete') {
                                  _deleteConversation(conv);
                                }
                              },
                              itemBuilder: (ctx) => [
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                        color: SadeedColors.charcoal,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        s.t('تعديل الاسم', 'Rename'),
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16,
                                        color: SadeedColors.errorCrimson,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        s.delete,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: SadeedColors.errorCrimson,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _switchConversation(conv);
                            },
                          ),
                        );
                      },
                    ),
            ),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: const BoxDecoration(
                color: SadeedColors.purePaper,
                border: Border(
                  top: BorderSide(color: SadeedColors.hairlineBorder),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.offline_bolt_rounded,
                    size: 15,
                    color: SadeedColors.deepForestGreen,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      s.t(
                        'يعمل محلياً 100% دون إنترنت',
                        '100% Offline Local Execution',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: SadeedColors.charcoalSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(SadeedStrings s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: const BoxDecoration(
        color: SadeedColors.recessedIvory,
        border: Border(
          bottom: BorderSide(color: SadeedColors.hairlineBorder),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.menu_book_rounded,
            size: 16,
            color: SadeedColors.deepForestGreen,
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                value: _selectedDocumentId,
                isDense: true,
                isExpanded: true,
                dropdownColor: SadeedColors.purePaper,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: SadeedColors.charcoal,
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      s.t('محادثة عامة (تلقائي)', 'General Chat (Auto)'),
                    ),
                  ),
                  if (_documents.isNotEmpty)
                    DropdownMenuItem<String?>(
                      value: _allDocsSentinel,
                      child: Text(
                        s.t('جميع المستندات المعالجة', 'All Processed Docs'),
                      ),
                    ),
                  ..._documents.map(
                    (d) => DropdownMenuItem<String?>(
                      value: d.id,
                      child: Text(
                        ArabicTextNormalizer.fix(d.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (val) => setState(() => _selectedDocumentId = val),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: SadeedColors.softSage,
              borderRadius: BorderRadius.circular(SadeedRadii.pill),
              border: Border.all(color: SadeedColors.sageBorder),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ExplanationStyle>(
                value: _selectedStyle,
                isDense: true,
                dropdownColor: SadeedColors.purePaper,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: SadeedColors.deepForestGreen,
                  fontWeight: FontWeight.w700,
                ),
                items: ExplanationStyle.values
                    .map(
                      (st) => DropdownMenuItem<ExplanationStyle>(
                        value: st,
                        child: Text(st.labelArabic),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedStyle = val);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(MessageEntity message, SadeedStrings s) {
    final isUser = message.role == 'user';
    final fixedContent = ArabicTextNormalizer.fix(message.content);
    final textDir = _detectTextDirection(fixedContent);
    final maxWidth = MediaQuery.of(context).size.width * (isUser ? 0.80 : 0.92);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!isUser)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SadeedLogo(size: 20, borderRadius: 6, showBorder: false),
                  const SizedBox(width: 6),
                  Text(
                    s.brandShort,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: SadeedColors.deepForestGreen,
                    ),
                  ),
                ],
              ),
            ),

          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isUser ? 16 : 16,
              vertical: isUser ? 12 : 14,
            ),
            constraints: BoxConstraints(maxWidth: maxWidth),
            decoration: BoxDecoration(
              color: isUser
                  ? SadeedColors.deepForestGreen
                  : SadeedColors.purePaper,
              borderRadius: BorderRadiusDirectional.only(
                topStart: const Radius.circular(18),
                topEnd: const Radius.circular(18),
                bottomStart: Radius.circular(isUser ? 18 : 4),
                bottomEnd: Radius.circular(isUser ? 4 : 18),
              ),
              border: isUser
                  ? null
                  : Border.all(color: SadeedColors.hairlineBorder),
            ),
            child: isUser
                ? SelectableText(
                    fixedContent,
                    textDirection: textDir,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      height: 1.55,
                    ),
                  )
                : SadeedMarkdownView(
                    data: fixedContent,
                    baseFontSize: 14.5,
                  ),
          ),

          if (!isUser) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (message.status == 'completed_llm' ||
                    message.status == 'fallback_offline')
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        message.status == 'completed_llm'
                            ? Icons.auto_awesome_rounded
                            : Icons.info_outline_rounded,
                        size: 12,
                        color: message.status == 'completed_llm'
                            ? SadeedColors.sageMuted
                            : SadeedColors.champagneGoldDark,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        message.status == 'completed_llm'
                            ? s.t(
                                'تم التوليد بواسطة ${message.modelName ?? "النموذج المحلي"}',
                                'Generated by ${message.modelName ?? "Local Model"}',
                              )
                            : s.t(
                                'رد احتياطي (النموذج اللغوي غير متصل)',
                                'Fallback response (LLM offline)',
                              ),
                        style: TextStyle(
                          fontSize: 11,
                          color: message.status == 'completed_llm'
                              ? SadeedColors.charcoalTertiary
                              : SadeedColors.champagneGoldDark,
                        ),
                      ),
                    ],
                  ),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: fixedContent));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(s.copied),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.copy_rounded,
                          size: 12,
                          color: SadeedColors.charcoalTertiary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          s.copy,
                          style: const TextStyle(
                            fontSize: 11,
                            color: SadeedColors.charcoalTertiary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],

          // Message Sources Citations
          if (!isUser && message.sources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SadeedColors.champagneGoldTint,
                borderRadius: BorderRadius.circular(SadeedRadii.md),
                border: Border.all(color: SadeedColors.goldBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.menu_book_outlined,
                        size: 14,
                        color: SadeedColors.champagneGoldDark,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s.t(
                          'المصادر المستند إليها (${message.sources.length}):',
                          'Referenced Sources (${message.sources.length}):',
                        ),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: SadeedColors.champagneGoldDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...message.sources.map(
                    (src) => Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '• ',
                            style: TextStyle(
                              color: SadeedColors.champagneGoldDark,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${src.documentTitle.isNotEmpty ? ArabicTextNormalizer.fix(src.documentTitle) : s.t("المستند", "Document")} — ${s.t("صفحة", "p.")} ${src.pageNumber} (${s.t("تطابق", "match")} ${(src.relevanceScore * 100).toStringAsFixed(0)}%)',
                              style: const TextStyle(
                                fontSize: 11.5,
                                height: 1.4,
                                color: SadeedColors.charcoal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThinkingBubble(SadeedStrings s) {
    if (_streamingText.trim().isNotEmpty) {
      final maxWidth = MediaQuery.of(context).size.width * 0.92;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SadeedLogo(size: 20, borderRadius: 6, showBorder: false),
                  const SizedBox(width: 6),
                  Text(
                    s.brandShort,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: SadeedColors.deepForestGreen,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              constraints: BoxConstraints(maxWidth: maxWidth),
              decoration: BoxDecoration(
                color: SadeedColors.purePaper,
                borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(18),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(4),
                  bottomEnd: Radius.circular(18),
                ),
                border: Border.all(color: SadeedColors.hairlineBorder),
              ),
              child: SadeedMarkdownView(
                data: _streamingText,
                baseFontSize: 14.5,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: SadeedColors.champagneGoldDark,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  s.t('جارٍ التوليد...', 'Generating...'),
                  style: const TextStyle(
                    fontSize: 11,
                    color: SadeedColors.charcoalTertiary,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: SadeedColors.softSage,
              borderRadius: BorderRadius.circular(SadeedRadii.lg),
              border: Border.all(color: SadeedColors.sageBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: SadeedColors.deepForestGreen,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  s.t(
                    'سديد يفكر ويصيغ الإجابة...',
                    'Sadeed is thinking...',
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: SadeedColors.deepForestGreen,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageInputField(SadeedStrings s) {
    DocumentEntity? attachedDoc;
    if (_selectedDocumentId != null) {
      try {
        attachedDoc = _documents.firstWhere((d) => d.id == _selectedDocumentId);
      } catch (_) {
        attachedDoc = null;
      }
    }

    return Container(
      decoration: const BoxDecoration(
        color: SadeedColors.purePaper,
        border: Border(top: BorderSide(color: SadeedColors.hairlineBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Uploading progress banner
            if (_isAttachingFile)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: const BoxDecoration(
                  color: SadeedColors.softSage,
                  border: Border(
                    bottom: BorderSide(color: SadeedColors.sageBorder),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        value: _attachProgress,
                        strokeWidth: 2.2,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _attachStatusText ?? 'جارٍ معالجة الملف...',
                        style: const TextStyle(
                          fontSize: 12,
                          color: SadeedColors.deepForestGreen,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Attached Document Active Pill
            if (!_isAttachingFile && attachedDoc != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: const BoxDecoration(
                  color: SadeedColors.softSage,
                  border: Border(
                    bottom: BorderSide(color: SadeedColors.sageBorder),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 16,
                      color: SadeedColors.deepForestGreen,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${s.t("مرتبط بـ:", "Linked to:")} ${ArabicTextNormalizer.fix(attachedDoc.title)} (${attachedDoc.pageCount} ${s.t("ص", "p.")})',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: SadeedColors.deepForestGreen,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _selectedDocumentId = null),
                      borderRadius: BorderRadius.circular(12),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: SadeedColors.charcoalSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Composer Model Selector Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 10, 2),
              child: Row(
                children: [
                  const Icon(
                    Icons.memory_rounded,
                    size: 14,
                    color: SadeedColors.sageMuted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.t('النموذج:', 'Model:'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: SadeedColors.charcoalTertiary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _installedModels.isEmpty
                        ? InkWell(
                            onTap: _showLlmServerDialog,
                            child: Text(
                              s.t(
                                'الوضع الاحتياطي — اضغط لتنزيل نموذج محلي',
                                'Fallback mode — tap to download local model',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: SadeedColors.champagneGoldDark,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          )
                        : DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _installedModels
                                      .any((m) => m.id == _selectedModelId)
                                  ? _selectedModelId
                                  : _installedModels.first.id,
                              isDense: true,
                              isExpanded: true,
                              dropdownColor: SadeedColors.purePaper,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: SadeedColors.deepForestGreen,
                              ),
                              items: _installedModels
                                  .map(
                                    (m) => DropdownMenuItem<String>(
                                      value: m.id,
                                      child: Text(
                                        m.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _isLoading
                                  ? null
                                  : (val) {
                                      if (val != null) {
                                        setState(() => _selectedModelId = val);
                                        unawaited(
                                          _llmService.modelManager
                                              .setActiveModel(val),
                                        );
                                      }
                                    },
                            ),
                          ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _isLoading ? null : _showLlmServerDialog,
                    icon: const Icon(Icons.tune_rounded, size: 14),
                    label: Text(
                      s.t('النماذج', 'Models'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),

            // Input Capsule Row
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: SadeedColors.warmIvory,
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  border: Border.all(color: SadeedColors.hairlineBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: s.t(
                        'إرفاق ملف PDF لهذه المحادثة',
                        'Attach PDF to this chat',
                      ),
                      icon: Icon(
                        Icons.attach_file_rounded,
                        size: 20,
                        color: _isAttachingFile
                            ? SadeedColors.charcoalTertiary
                            : SadeedColors.deepForestGreen,
                      ),
                      onPressed: _isAttachingFile || _isLoading
                          ? null
                          : _pickAndAttachFile,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        maxLines: 4,
                        minLines: 1,
                        textInputAction: TextInputAction.send,
                        style: const TextStyle(
                          fontSize: 14,
                          color: SadeedColors.charcoal,
                        ),
                        decoration: InputDecoration(
                          hintText: attachedDoc != null
                              ? s.t(
                                  'اسأل عن "${ArabicTextNormalizer.fix(attachedDoc.title)}"...',
                                  'Ask about "${ArabicTextNormalizer.fix(attachedDoc.title)}"...',
                                )
                              : s.t(
                                  'اسأل أي سؤال أو أرفق ملف PDF...',
                                  'Ask a question or attach a PDF...',
                                ),
                          hintStyle: const TextStyle(
                            fontSize: 13.5,
                            color: SadeedColors.charcoalTertiary,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: _isLoading
                              ? SadeedColors.errorCrimson
                              : SadeedColors.deepForestGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(40, 40),
                        ),
                        icon: Icon(
                          _isLoading
                              ? Icons.stop_rounded
                              : Icons.arrow_upward_rounded,
                          size: 20,
                        ),
                        tooltip: _isLoading
                            ? s.t('إيقاف التوليد', 'Stop')
                            : s.t('إرسال', 'Send'),
                        onPressed:
                            _isLoading ? _stopGeneration : _sendMessage,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyChatState(SadeedStrings s) {
    final prompts = [
      s.t('لخّص أهم الأفكار في الملف', 'Summarize key concepts in the file'),
      s.t('اشرح المفهوم بأسلوب مبسط', 'Explain this concept simply'),
      s.t('أنشئ نقاط مراجعة سريعة', 'Create quick study review points'),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SadeedLogo(size: 76, borderRadius: 19),
              const SizedBox(height: 18),
              Text(
                s.t('أهلاً بك في سديد', 'Welcome to Sadeed'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: SadeedColors.deepForestGreen,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.t(
                  'مساعدك الدراسي الذكي يعمل على جهازك 100% دون إنترنت. أرفق كتاباً أو مذكرة وابدأ بسؤالي فوراً.',
                  'Your AI study companion runs 100% locally offline. Attach a PDF or ask any study question below.',
                ),
                style: const TextStyle(
                  fontSize: 13.5,
                  color: SadeedColors.charcoalSecondary,
                  height: 1.6,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: prompts
                    .map(
                      (p) => ActionChip(
                        backgroundColor: SadeedColors.purePaper,
                        side: const BorderSide(
                          color: SadeedColors.hairlineBorder,
                        ),
                        label: Text(
                          p,
                          style: const TextStyle(
                            fontSize: 12,
                            color: SadeedColors.charcoal,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        onPressed: () {
                          _textController.text = p;
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                icon: const Icon(Icons.attach_file_rounded, size: 18),
                label: Text(
                  s.t('إرفاق ملف PDF للبدء', 'Attach a PDF to start'),
                ),
                onPressed: _isAttachingFile || _isLoading
                    ? null
                    : _pickAndAttachFile,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
