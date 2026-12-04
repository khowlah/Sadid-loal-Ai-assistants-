import 'dart:io';
import 'dart:ui' as ui;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';
import '../../core/utils/arabic_text_normalizer.dart';

/// Abstraction over offline OCR for scanned or mixed PDF pages.
abstract class PdfOcrEngine {
  Future<Map<int, String>> extractTextForPages(
    File pdfFile,
    List<int> pageNumbers, {
    void Function(int completed, int total)? onPageProgress,
  });
}

/// Offline Arabic + English OCR engine powered by `pdfrx` (PDFium page rasterization)
/// and `flutter_tesseract_ocr` (`ara+eng` tessdata_fast bundled in assets).
class TesseractPdfOcrService implements PdfOcrEngine {
  final String language;

  const TesseractPdfOcrService({this.language = 'ara+eng'});

  @override
  Future<Map<int, String>> extractTextForPages(
    File pdfFile,
    List<int> pageNumbers, {
    void Function(int completed, int total)? onPageProgress,
  }) async {
    final Map<int, String> results = {};
    if (pageNumbers.isEmpty) return results;

    final tempDir = await getTemporaryDirectory();
    PdfDocument? document;

    try {
      document = await PdfDocument.openFile(pdfFile.path);
      final totalPages = document.pages.length;

      for (int idx = 0; idx < pageNumbers.length; idx++) {
        final pageNum = pageNumbers[idx];
        if (pageNum < 1 || pageNum > totalPages) continue;

        final page = document.pages[pageNum - 1];
        // Render at ~2x scale (clamped to avoid OOM on huge pages)
        final targetWidth = (page.width * 2.0).round().clamp(800, 2200);
        final targetHeight = (page.height * 2.0).round().clamp(800, 3000);

        final pageImage = await page.render(
          width: targetWidth,
          height: targetHeight,
        );

        if (pageImage != null) {
          File? tempPng;
          try {
            final uiImage = await pageImage.createImage();
            final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
            uiImage.dispose();

            if (byteData != null) {
              tempPng = File(p.join(
                tempDir.path,
                'sadid_ocr_${DateTime.now().microsecondsSinceEpoch}_p$pageNum.png',
              ));
              await tempPng.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

              final rawText = await TesseractOcr.extractText(
                tempPng.path,
                config: OCRConfig(
                  language: language,
                  engine: OCREngine.tesseract,
                  options: const {
                    'psm': '3',
                    'preserve_interword_spaces': '1',
                  },
                ),
              );
              results[pageNum] = ArabicTextNormalizer.fix(rawText.trim());
            }
          } finally {
            pageImage.dispose();
            if (tempPng != null && await tempPng.exists()) {
              try {
                await tempPng.delete();
              } catch (_) {}
            }
          }
        }

        onPageProgress?.call(idx + 1, pageNumbers.length);
      }
    } finally {
      await document?.dispose();
    }

    return results;
  }
}
