import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../ai/rag/document_processing_service.dart';
import '../../core/utils/arabic_linguistics.dart';
import '../../core/utils/arabic_text_normalizer.dart';
import '../../data/repositories/document_repository.dart';
import '../../domain/entities/document_entity.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_ui_components.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final DocumentRepository _docRepo = DocumentRepository();
  final DocumentProcessingService _processingService = DocumentProcessingService();

  List<DocumentEntity> _documents = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String? _processingStatusText;
  double _processingProgress = 0.0;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = true);
    try {
      final docs = await _docRepo.getAllDocuments();
      if (mounted) {
        setState(() {
          _documents = docs;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickAndImportPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (result == null || result.files.isEmpty || result.files.single.path == null) {
        return;
      }

      final file = File(result.files.single.path!);

      setState(() {
        _isImporting = true;
        _processingStatusText = 'جارٍ نسخ وحفظ الملف محلياً...';
        _processingProgress = 0.1;
      });

      final importedDoc = await _processingService.importDocument(file);
      await _loadDocuments();

      await _processingService.processDocument(
        importedDoc.id,
        onProgress: (progress, status) {
          if (mounted) {
            setState(() {
              _processingProgress = progress;
              _processingStatusText = status;
            });
          }
        },
      );

      await _loadDocuments();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم استيراد ومعالجة الملف بنجاح!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء الاستيراد: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _processingStatusText = null;
        });
      }
    }
  }

  Future<void> _reprocessDocument(DocumentEntity doc) async {
    if (_isImporting) return;
    final cleanTitle = ArabicTextNormalizer.fix(doc.title);

    setState(() {
      _isImporting = true;
      _processingStatusText = 'جارٍ إعادة معالجة $cleanTitle...';
      _processingProgress = 0.2;
    });

    try {
      await _processingService.reprocessDocument(
        doc.id,
        onProgress: (prog, stat) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStatusText = stat;
            });
          }
        },
      );

      await _loadDocuments();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إعادة المعالجة بنجاح!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذرت إعادة المعالجة: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _processingStatusText = null;
        });
      }
    }
  }

  Future<void> _deleteDocument(DocumentEntity doc) async {
    final cleanTitle = ArabicTextNormalizer.fix(doc.title);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text(
          'هل أنت متأكد من رغبتك في حذف ملف "$cleanTitle" وكافة المقاطع المرتبطة به؟',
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
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _processingService.deleteDocument(doc.id);
      await _loadDocuments();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف المستند بنجاح.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final normQuery = ArabicLinguistics.normalize(ArabicTextNormalizer.fix(_searchQuery));
    final filtered = _documents.where((d) {
      if (normQuery.isEmpty) return true;
      final normTitle = ArabicLinguistics.normalize(ArabicTextNormalizer.fix(d.title));
      final normFile = ArabicLinguistics.normalize(ArabicTextNormalizer.fix(d.originalFileName));
      return normTitle.contains(normQuery) || normFile.contains(normQuery);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('مكتبتي الدراسية', 'Study Library')),
        actions: [
          if (_documents.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: Center(
                child: SadeedStatusPill(
                  label: s.t('${_documents.length} مستند', '${_documents.length} files'),
                ),
              ),
            ),
          IconButton(
            tooltip: s.refresh,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: _loadDocuments,
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: SadeedColors.hairlineBorder),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isImporting ? null : _pickAndImportPdf,
        icon: const Icon(Icons.upload_file_rounded, size: 20),
        label: Text(s.t('إضافة ملف PDF', 'Add PDF')),
      ),
      body: Column(
        children: [
          if (_isImporting)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(
                color: SadeedColors.softSage,
                border: Border(
                  bottom: BorderSide(color: SadeedColors.sageBorder),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _processingStatusText ?? 'جارٍ المعالجة...',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: SadeedColors.deepForestGreen,
                          ),
                        ),
                      ),
                      Text(
                        '${(_processingProgress * 100).toInt()}%',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: SadeedColors.deepForestGreen,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _processingProgress,
                      minHeight: 5,
                    ),
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              decoration: InputDecoration(
                hintText: s.t('ابحث في مستنداتك الدراسية...', 'Search your study documents...'),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: SadeedColors.charcoalTertiary,
                ),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  borderSide: const BorderSide(color: SadeedColors.hairlineBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  borderSide: const BorderSide(color: SadeedColors.hairlineBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(SadeedRadii.pill),
                  borderSide: const BorderSide(
                    color: SadeedColors.deepForestGreen,
                    width: 1.4,
                  ),
                ),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),

          Expanded(
            child: _isLoading
                ? SadeedLoadingState(
                    message: s.t('جارٍ تحميل المكتبة...', 'Loading library...'),
                  )
                : filtered.isEmpty
                    ? _buildEmptyState(s)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (ctx, idx) => _buildDocumentCard(filtered[idx], s),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentCard(DocumentEntity doc, SadeedStrings s) {
    final sizeKb = (doc.fileSize / 1024).toStringAsFixed(1);
    final statusColor = _getStatusColor(doc.processingStatus);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: SadeedColors.softSage,
                  borderRadius: BorderRadius.circular(SadeedRadii.md),
                  border: Border.all(color: SadeedColors.sageBorder),
                ),
                child: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: statusColor,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ArabicTextNormalizer.fix(doc.title),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: SadeedColors.charcoal,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${doc.pageCount} ${s.t("صفحة", "pages")} • $sizeKb KB • ${doc.language == "ar" ? s.t("عربي", "Arabic") : s.t("إنجليزي", "English")}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: SadeedColors.charcoalTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildStatusPill(doc.processingStatus),
            ],
          ),
          if (doc.processingError != null && doc.processingError!.isNotEmpty) ...[
            const SizedBox(height: 10),
            SadeedBanner.error(
              message: ArabicTextNormalizer.fix(doc.processingError!),
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _isImporting ? null : () => _reprocessDocument(doc),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: Text(s.t('إعادة المعالجة', 'Reprocess')),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: s.t('حذف المستند', 'Delete document'),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: SadeedColors.errorCrimson,
                ),
                onPressed: () => _deleteDocument(doc),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusPill(ProcessingStatus status) {
    final text = _getStatusLabel(status);
    return switch (status) {
      ProcessingStatus.completed => SadeedStatusPill.success(label: text),
      ProcessingStatus.processing => SadeedStatusPill(
          label: text,
          backgroundColor: SadeedColors.infoTint,
          foregroundColor: SadeedColors.infoTeal,
        ),
      ProcessingStatus.needsOcr => SadeedStatusPill.warning(label: text),
      ProcessingStatus.failed => SadeedStatusPill.error(label: text),
      ProcessingStatus.pending => SadeedStatusPill(
          label: text,
          backgroundColor: SadeedColors.recessedIvory,
          foregroundColor: SadeedColors.charcoalSecondary,
          borderColor: SadeedColors.hairlineBorder,
        ),
    };
  }

  Color _getStatusColor(ProcessingStatus status) {
    switch (status) {
      case ProcessingStatus.completed:
        return SadeedColors.deepForestGreen;
      case ProcessingStatus.processing:
        return SadeedColors.infoTeal;
      case ProcessingStatus.needsOcr:
        return SadeedColors.warningAmber;
      case ProcessingStatus.failed:
        return SadeedColors.errorCrimson;
      case ProcessingStatus.pending:
        return SadeedColors.charcoalTertiary;
    }
  }

  String _getStatusLabel(ProcessingStatus status) {
    switch (status) {
      case ProcessingStatus.completed:
        return 'جاهز للاستعلام';
      case ProcessingStatus.processing:
        return 'جارٍ المعالجة';
      case ProcessingStatus.needsOcr:
        return 'يحتاج OCR';
      case ProcessingStatus.failed:
        return 'فشلت المعالجة';
      case ProcessingStatus.pending:
        return 'قيد الانتظار';
    }
  }

  Widget _buildEmptyState(SadeedStrings s) {
    final hasSearch = _searchQuery.trim().isNotEmpty;
    return SadeedEmptyState(
      icon: hasSearch ? Icons.search_off_rounded : Icons.folder_open_rounded,
      title: hasSearch
          ? s.t('لا توجد نتائج مطابقة', 'No matching documents')
          : s.t('مكتبتك فارغة حالياً', 'Your library is empty'),
      subtitle: hasSearch
          ? s.t('جرب البحث بكلمة مفتاحية مختلفة.', 'Try searching with a different keyword.')
          : s.t(
              'أضف كتبك ومذكراتك بصيغة PDF لتتم معالجتها وفهرستها محلياً على جهازك.',
              'Add your PDF books and notes to process and index them locally on your device.',
            ),
      action: hasSearch
          ? null
          : FilledButton.icon(
              onPressed: _isImporting ? null : _pickAndImportPdf,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(s.t('إضافة أول ملف PDF', 'Add your first PDF')),
            ),
    );
  }
}
