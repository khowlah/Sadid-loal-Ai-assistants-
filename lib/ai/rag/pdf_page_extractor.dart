import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../../core/utils/arabic_text_normalizer.dart';

class ExtractedPage {
  final int pageNumber;
  final String text;
  final bool isEmptyOrScanned;

  ExtractedPage({
    required this.pageNumber,
    required this.text,
    required this.isEmptyOrScanned,
  });
}

class PdfExtractionResult {
  final List<ExtractedPage> pages;
  final int pageCount;
  final bool needsOcr;
  final String language;

  PdfExtractionResult({
    required this.pages,
    required this.pageCount,
    required this.needsOcr,
    required this.language,
  });
}

class PdfLimitException implements Exception {
  final String message;
  PdfLimitException(this.message);
  @override
  String toString() => message;
}

class PdfPageExtractor {
  static const int maxFileSizeBytes = 50 * 1024 * 1024; // 50 MB
  static const int maxPageCount = 500;

  Future<PdfExtractionResult> extract(File pdfFile) async {
    final fileSize = await pdfFile.length();
    if (fileSize > maxFileSizeBytes) {
      throw PdfLimitException(
        'حجم ملف PDF كبير جداً (${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB). الحد الأقصى 50 ميجابايت.',
      );
    }

    final filePath = pdfFile.path;
    return Isolate.run(() => _extractInIsolate(filePath));
  }

  static Future<PdfExtractionResult> _extractInIsolate(String filePath) async {
    final extractorInstance = PdfPageExtractor();
    final bytes = await File(filePath).readAsBytes();

    // 1. Primary engine: Syncfusion Flutter PDF (full spec: fonts, ToUnicode, FlateDecode)
    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: bytes);
      final PdfTextExtractor extractor = PdfTextExtractor(document);
      final int count = document.pages.count;
      if (count > maxPageCount) {
        throw PdfLimitException(
          'عدد صفحات الملف ($count) يتجاوز الحد الأقصى المسموح به ($maxPageCount صفحة).',
        );
      }
      final List<ExtractedPage> pages = [];
      int totalTextLength = 0;

      for (int i = 0; i < count; i++) {
        String pageText = '';
        try {
          final List<TextLine> lines = extractor.extractTextLines(
            startPageIndex: i,
            endPageIndex: i,
          );
          if (lines.isNotEmpty) {
            pageText = extractorInstance._assembleLinesInReadingOrder(lines);
          } else {
            pageText = extractor.extractText(startPageIndex: i, endPageIndex: i);
          }
        } catch (_) {
          try {
            pageText = extractor.extractText(startPageIndex: i, endPageIndex: i);
          } catch (_) {
            pageText = '';
          }
        }

        final fixedText = ArabicTextNormalizer.fix(pageText.trim());
        totalTextLength += fixedText.length;
        pages.add(ExtractedPage(
          pageNumber: i + 1,
          text: fixedText,
          isEmptyOrScanned: fixedText.length < 10,
        ));
      }

      if (pages.isNotEmpty) {
        final bool hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(pages.map((p) => p.text).join(' '));
        final bool needsOcr = totalTextLength < 10;

        return PdfExtractionResult(
          pages: pages,
          pageCount: count > 0 ? count : 1,
          needsOcr: needsOcr,
          language: hasArabic ? 'ar' : 'en',
        );
      }
    } on PdfLimitException {
      rethrow;
    } catch (_) {
      // If Syncfusion fails on corrupted/unusual headers, fall back to manual extraction
    } finally {
      document?.dispose();
    }

    // 2. Fallback engine: Manual byte stream extraction
    return extractorInstance._fallbackExtract(bytes);
  }

  /// Groups extracted PDF TextLines into visual rows (top-to-bottom) and orders
  /// segments within each row RTL for Arabic or LTR for Latin text.
  String _assembleLinesInReadingOrder(List<TextLine> lines) {
    if (lines.isEmpty) return '';

    final sorted = List<TextLine>.from(lines)
      ..sort((a, b) => a.bounds.top.compareTo(b.bounds.top));

    final List<List<TextLine>> rows = [];
    const double rowTolerance = 6.0;

    for (final line in sorted) {
      if (line.text.trim().isEmpty) continue;
      if (rows.isEmpty) {
        rows.add([line]);
      } else {
        final lastRow = rows.last;
        final avgTop = lastRow.map((l) => l.bounds.top).reduce((a, b) => a + b) / lastRow.length;
        if ((line.bounds.top - avgTop).abs() <= rowTolerance) {
          lastRow.add(line);
        } else {
          rows.add([line]);
        }
      }
    }

    final arabicRegex = RegExp(r'[\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF]');
    final buffer = StringBuffer();

    for (final row in rows) {
      final rowHasArabic = row.any((l) => arabicRegex.hasMatch(l.text));
      row.sort((a, b) => rowHasArabic
          ? b.bounds.left.compareTo(a.bounds.left)
          : a.bounds.left.compareTo(b.bounds.left));

      final fixedParts = row
          .map((l) => ArabicTextNormalizer.fix(l.text.trim()))
          .where((t) => t.isNotEmpty)
          .toList();

      if (fixedParts.isNotEmpty) {
        buffer.writeln(fixedParts.join(' '));
      }
    }

    return buffer.toString().trim();
  }

  PdfExtractionResult _fallbackExtract(List<int> bytes) {
    final List<ExtractedPage> pages = [];
    try {
      final rawPdf = latin1.decode(bytes);

      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(rawPdf);
      int estimatedPageCount = pageMatches.length;
      if (estimatedPageCount == 0) estimatedPageCount = 1;

      final streamRegex = RegExp(r'stream[\r\n]+(.*?)[\r\n]+endstream', dotAll: true);
      final streamMatches = streamRegex.allMatches(rawPdf).toList();

      final List<String> extractedPageTexts = [];
      String currentBuffer = '';

      for (final match in streamMatches) {
        final streamData = match.group(1) ?? '';
        final uncompressed = _tryDecompressStream(streamData);
        final pageText = _extractTextFromContentStream(uncompressed.isNotEmpty ? uncompressed : streamData);

        if (pageText.trim().isNotEmpty) {
          currentBuffer += (currentBuffer.isEmpty ? '' : '\n') + pageText.trim();
        }

        if (currentBuffer.length > 300 || match == streamMatches.last) {
          if (currentBuffer.trim().isNotEmpty) {
            extractedPageTexts.add(currentBuffer.trim());
          }
          currentBuffer = '';
        }
      }

      if (extractedPageTexts.isEmpty) {
        final directText = _extractDirectStrings(rawPdf);
        if (directText.isNotEmpty) {
          extractedPageTexts.add(directText);
        }
      }

      final int actualPageCount = extractedPageTexts.isNotEmpty
          ? (estimatedPageCount > extractedPageTexts.length ? estimatedPageCount : extractedPageTexts.length)
          : estimatedPageCount;

      int totalTextLength = 0;
      for (int i = 0; i < actualPageCount; i++) {
        final text = i < extractedPageTexts.length ? extractedPageTexts[i] : '';
        final fixedText = ArabicTextNormalizer.fix(text.trim());
        totalTextLength += fixedText.length;
        pages.add(ExtractedPage(
          pageNumber: i + 1,
          text: fixedText,
          isEmptyOrScanned: fixedText.length < 10,
        ));
      }

      final bool needsOcr = totalTextLength < 10;
      final bool hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(pages.map((p) => p.text).join(' '));

      return PdfExtractionResult(
        pages: pages,
        pageCount: actualPageCount,
        needsOcr: needsOcr,
        language: hasArabic ? 'ar' : 'en',
      );
    } catch (_) {
      pages.add(ExtractedPage(pageNumber: 1, text: '', isEmptyOrScanned: true));
      return PdfExtractionResult(
        pages: pages,
        pageCount: 1,
        needsOcr: true,
        language: 'ar',
      );
    }
  }

  String _tryDecompressStream(String raw) {
    try {
      final bytes = latin1.encode(raw);
      final decompressed = zlib.decode(bytes);
      return utf8.decode(decompressed, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  String _extractTextFromContentStream(String content) {
    final StringBuffer sb = StringBuffer();

    final btEtRegex = RegExp(r'BT(.*?)ET', dotAll: true);
    for (final block in btEtRegex.allMatches(content)) {
      final blockText = block.group(1) ?? '';

      final tjRegex = RegExp(r'\((.*?)\)\s*Tj');
      for (final m in tjRegex.allMatches(blockText)) {
        sb.writeln(_unescapePdfString(m.group(1) ?? ''));
      }

      final arrayRegex = RegExp(r'\[(.*?)\]\s*TJ', dotAll: true);
      for (final m in arrayRegex.allMatches(blockText)) {
        final arrayContent = m.group(1) ?? '';
        final innerStrings = RegExp(r'\((.*?)\)').allMatches(arrayContent);
        final parts = innerStrings.map((s) => _unescapePdfString(s.group(1) ?? '')).join(' ');
        if (parts.trim().isNotEmpty) {
          sb.writeln(parts);
        }
      }
    }

    return sb.toString();
  }

  String _extractDirectStrings(String raw) {
    final sb = StringBuffer();
    final tjRegex = RegExp(r"\(([\u0600-\u06FFa-zA-Z0-9\s.,!?؟]{4,})\)\s*(?:Tj|'|\x22)");
    for (final m in tjRegex.allMatches(raw)) {
      sb.writeln(_unescapePdfString(m.group(1) ?? ''));
    }
    return sb.toString();
  }

  String _unescapePdfString(String input) {
    return input
        .replaceAll(r'\(', '(')
        .replaceAll(r'\)', ')')
        .replaceAll(r'\\', r'\')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\r', '')
        .replaceAll(r'\t', ' ');
  }
}
