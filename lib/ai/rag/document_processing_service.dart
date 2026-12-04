import 'dart:io';
import 'package:uuid/uuid.dart';
import '../../core/storage/local_storage_service.dart';
import '../../data/repositories/achievement_repository.dart';
import '../../data/repositories/document_repository.dart';
import '../../domain/contracts/contracts.dart';
import '../../domain/entities/achievement_entity.dart';
import '../../domain/entities/document_entity.dart';
import '../embeddings/local_embedding_service.dart';
import 'local_vector_store.dart';
import 'pdf_ocr_service.dart';
import 'pdf_page_extractor.dart';
import 'text_chunker.dart';

class DocumentProcessingService implements DocumentProcessingContract {
  final DocumentRepository _docRepo;
  final LocalStorageService _storageService;
  final PdfPageExtractor _extractor;
  final PdfOcrEngine _ocrEngine;
  final TextChunker _chunker;
  final LocalEmbeddingService _embeddingService;
  final LocalVectorStore _vectorStore;
  final AchievementRepository _achievementRepo;
  final Uuid _uuid = const Uuid();

  DocumentProcessingService({
    DocumentRepository? docRepo,
    LocalStorageService? storageService,
    PdfPageExtractor? extractor,
    PdfOcrEngine? ocrEngine,
    TextChunker? chunker,
    LocalEmbeddingService? embeddingService,
    LocalVectorStore? vectorStore,
    AchievementRepository? achievementRepo,
  })  : _docRepo = docRepo ?? DocumentRepository(),
        _storageService = storageService ?? LocalStorageService(),
        _extractor = extractor ?? PdfPageExtractor(),
        _ocrEngine = ocrEngine ?? const TesseractPdfOcrService(),
        _chunker = chunker ?? const TextChunker(),
        _embeddingService = embeddingService ?? LocalEmbeddingService(),
        _vectorStore = vectorStore ?? LocalVectorStore(),
        _achievementRepo = achievementRepo ?? AchievementRepository();

  static const int maxFileSizeBytes = 50 * 1024 * 1024; // 50 MB

  @override
  Future<DocumentEntity> importDocument(File sourceFile, {String? customTitle}) async {
    final sourceLength = await sourceFile.length();
    if (sourceLength > maxFileSizeBytes) {
      throw Exception('حجم الملف يتجاوز الحد الأقصى المسموح به (50 ميجابايت).');
    }

    final fileName = sourceFile.uri.pathSegments.last;
    final title = customTitle ?? fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final docId = _uuid.v4();

    // 1. Save locally to app storage
    final savedFile = await _storageService.saveDocumentLocally(sourceFile, '${docId}_$fileName');
    final checksum = await _storageService.calculateChecksum(savedFile);
    final fileSize = await savedFile.length();

    final doc = DocumentEntity(
      id: docId,
      title: title,
      originalFileName: fileName,
      localPath: savedFile.path,
      fileSize: fileSize,
      checksum: checksum,
      processingStatus: ProcessingStatus.pending,
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );

    await _docRepo.insertDocument(doc);
    return doc;
  }

  @override
  Future<void> processDocument(String documentId, {void Function(double progress, String status)? onProgress}) async {
    final doc = await _docRepo.getDocumentById(documentId);
    if (doc == null) return;

    onProgress?.call(0.1, 'جارٍ استخراج الصفحات...');
    final file = File(doc.localPath);
    if (!await file.exists()) {
      await _docRepo.updateDocument(DocumentEntity(
        id: doc.id,
        title: doc.title,
        originalFileName: doc.originalFileName,
        localPath: doc.localPath,
        fileSize: doc.fileSize,
        checksum: doc.checksum,
        processingStatus: ProcessingStatus.failed,
        processingError: 'الملف غير موجود في الذاكرة المحلية.',
        createdAt: doc.createdAt,
        updatedAt: DateTime.now().toUtc(),
      ));
      return;
    }

    try {
      // 2. Extraction + Offline OCR for scanned/mixed pages
      final extraction = await _extractor.extract(file);
      final scannedPageNumbers = extraction.pages
          .where((p) => p.isEmptyOrScanned)
          .map((p) => p.pageNumber)
          .toList();

      Map<int, String> ocrTexts = const {};
      if (scannedPageNumbers.isNotEmpty) {
        onProgress?.call(0.2, 'جارٍ التعرف الضوئي على الصفحات المصورة (${scannedPageNumbers.length})...');
        try {
          ocrTexts = await _ocrEngine.extractTextForPages(
            file,
            scannedPageNumbers,
            onPageProgress: (done, total) {
              onProgress?.call(0.2 + (0.2 * (done / total)), 'قراءة OCR صفحة $done من $total...');
            },
          );
        } catch (_) {
          // If OCR fails (e.g. unsupported platform or low memory), keep extracted text for non-scanned pages
          ocrTexts = const {};
        }
      }

      final List<DocumentPageEntity> pageEntities = [];
      int totalTextLen = 0;

      for (final ep in extraction.pages) {
        final ocrText = ocrTexts[ep.pageNumber];
        final finalText = (ep.isEmptyOrScanned && ocrText != null && ocrText.trim().isNotEmpty)
            ? ocrText.trim()
            : ep.text;
        totalTextLen += finalText.length;

        final status = ep.isEmptyOrScanned
            ? (finalText.length >= 10 ? 'ocr_success' : 'scanned_or_empty')
            : 'success';

        pageEntities.add(DocumentPageEntity(
          id: _uuid.v4(),
          documentId: doc.id,
          pageNumber: ep.pageNumber,
          extractedText: finalText,
          extractionStatus: status,
          createdAt: DateTime.now().toUtc(),
        ));
      }
      await _docRepo.insertPages(pageEntities);

      if (totalTextLen < 10) {
        await _docRepo.updateDocument(DocumentEntity(
          id: doc.id,
          title: doc.title,
          originalFileName: doc.originalFileName,
          localPath: doc.localPath,
          fileSize: doc.fileSize,
          checksum: doc.checksum,
          pageCount: extraction.pageCount,
          language: extraction.language,
          processingStatus: ProcessingStatus.needsOcr,
          processingError: 'تعذر استخراج نص مقروء من الصفحات المصورة.',
          needsOcr: true,
          extractedTextAvailable: false,
          createdAt: doc.createdAt,
          updatedAt: DateTime.now().toUtc(),
          lastProcessedAt: DateTime.now().toUtc(),
        ));
        onProgress?.call(1.0, 'تعذر استخراج نص مقروء من الملف.');
        return;
      }

      onProgress?.call(0.4, 'جارٍ تقسيم المستند إلى مقاطع دلالية...');

      // 3. Chunking
      final pagesMapList = pageEntities.map((p) => {
        'pageNumber': p.pageNumber,
        'pageId': p.id,
        'text': p.extractedText,
      }).toList();

      final chunksData = _chunker.chunkPages(pagesMapList);
      onProgress?.call(0.6, 'جارٍ استخراج المتجهات الدلالية...');

      // 4. Embedding (uses independent E5 neural model if installed, otherwise falls back to hash)
      final List<DocumentChunkEntity> chunkEntities = [];
      for (int i = 0; i < chunksData.length; i++) {
        final cd = chunksData[i];
        final embedding = await _embeddingService.embedPassage(cd.content);

        chunkEntities.add(DocumentChunkEntity(
          id: _uuid.v4(),
          documentId: doc.id,
          pageId: cd.pageId,
          chunkIndex: i,
          content: cd.content,
          pageStart: cd.pageStart,
          pageEnd: cd.pageEnd,
          embedding: embedding,
          embeddingModelId: _embeddingService.activeModelId,
          createdAt: DateTime.now().toUtc(),
        ));

        if (chunksData.isNotEmpty && (i + 1) % 20 == 0) {
          final ratio = (i + 1) / chunksData.length;
          onProgress?.call(0.6 + (0.3 * ratio), 'جارٍ فهرسة المقاطع (${i + 1}/${chunksData.length})...');
        }
      }

      // 5. Save to Vector Store & DB
      await _vectorStore.saveChunks(chunkEntities);

      // 6. Build compact structural outline & knowledge digest (zero LLM overhead)
      final outline = _buildDocumentOutline(pageEntities);
      final summary = _buildDocumentDigest(doc.title, pageEntities, outline);

      // Update document status to completed
      await _docRepo.updateDocument(DocumentEntity(
        id: doc.id,
        title: doc.title,
        originalFileName: doc.originalFileName,
        localPath: doc.localPath,
        fileSize: doc.fileSize,
        checksum: doc.checksum,
        pageCount: extraction.pageCount,
        language: extraction.language,
        processingStatus: ProcessingStatus.completed,
        extractedTextAvailable: true,
        needsOcr: false,
        documentSummary: summary,
        documentOutline: outline,
        createdAt: doc.createdAt,
        updatedAt: DateTime.now().toUtc(),
        lastProcessedAt: DateTime.now().toUtc(),
      ));

      // Record Achievement Event
      await _achievementRepo.recordEvent(AchievementEventEntity(
        id: _uuid.v4(),
        eventType: 'knowledgeExplorer',
        referenceId: doc.id,
        eventDetails: 'تم استيراد ومعالجة ملف ${doc.title} بنجاح.',
        createdAt: DateTime.now().toUtc(),
      ));

      onProgress?.call(1.0, 'اكتملت المعالجة بنجاح!');
    } catch (e) {
      await _docRepo.updateDocument(DocumentEntity(
        id: doc.id,
        title: doc.title,
        originalFileName: doc.originalFileName,
        localPath: doc.localPath,
        fileSize: doc.fileSize,
        checksum: doc.checksum,
        processingStatus: ProcessingStatus.failed,
        processingError: e.toString(),
        createdAt: doc.createdAt,
        updatedAt: DateTime.now().toUtc(),
      ));
      rethrow;
    }
  }

  @override
  Future<void> deleteDocument(String documentId) async {
    final doc = await _docRepo.getDocumentById(documentId);
    if (doc != null) {
      await _storageService.deleteLocalFile(doc.localPath);
    }
    await _vectorStore.deleteByDocumentId(documentId);
    await _docRepo.deleteDocument(documentId);
  }

  @override
  Future<void> reprocessDocument(String documentId, {void Function(double progress, String status)? onProgress}) async {
    await _vectorStore.deleteByDocumentId(documentId);
    await _docRepo.deletePagesByDocumentId(documentId);
    await processDocument(documentId, onProgress: onProgress);
  }

  String _buildDocumentOutline(List<DocumentPageEntity> pages) {
    final headings = <String>[];
    final headingRegex = RegExp(
      r'^(?:الفصل|الوحدة|الدرس|المبحث|المحور|مقدمة|خاتمة|ملخص|Chapter|Section|Unit)\b',
      caseSensitive: false,
    );
    for (final page in pages) {
      final lines = page.extractedText.split('\n');
      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line.length < 4 || line.length > 75) continue;
        if (headingRegex.hasMatch(line) || line.endsWith(':') || line.endsWith('：')) {
          final clean = line.replaceAll(RegExp(r'[:：]+$'), '').trim();
          final entry = '$clean (ص ${page.pageNumber})';
          if (!headings.contains(entry)) {
            headings.add(entry);
          }
          if (headings.length >= 8) return headings.join(' | ');
        }
      }
    }
    return headings.join(' | ');
  }

  String _buildDocumentDigest(
    String title,
    List<DocumentPageEntity> pages,
    String outline,
  ) {
    final buffer = StringBuffer('المستند «$title» (${pages.length} صفحة)');
    if (outline.isNotEmpty) {
      buffer.write(' | المحاور: $outline');
    }
    final opening = pages
        .where((p) => p.extractedText.trim().isNotEmpty)
        .take(2)
        .map((p) => p.extractedText.replaceAll(RegExp(r'\s+'), ' ').trim())
        .join(' ');
    if (opening.isNotEmpty) {
      final snippet = opening.length > 220 ? '${opening.substring(0, 220)}...' : opening;
      buffer.write(' | نبذة: $snippet');
    }
    return buffer.toString();
  }
}
