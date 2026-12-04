import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:rag_pdf_app/ai/embeddings/local_embedding_service.dart';
import 'package:rag_pdf_app/ai/embeddings/neural_embedding_adapter.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/rag/document_processing_service.dart';
import 'package:rag_pdf_app/ai/rag/local_vector_store.dart';
import 'package:rag_pdf_app/ai/rag/pdf_ocr_service.dart';
import 'package:rag_pdf_app/core/database/app_database.dart';
import 'package:rag_pdf_app/core/storage/local_storage_service.dart';
import 'package:rag_pdf_app/data/repositories/document_repository.dart';
import 'package:rag_pdf_app/domain/entities/document_entity.dart';

class _FakeNeuralE5Adapter implements NeuralEmbeddingAdapter {
  bool _loaded = false;
  String? _modelId;
  final List<String> embeddedInputs = [];
  bool shouldThrowOnEmbed = false;

  @override
  bool get isLoaded => _loaded;

  @override
  String? get loadedModelId => _modelId;

  @override
  Future<void> loadModel(EmbeddingModelSpec spec, String filePath, {required int threads}) async {
    _loaded = true;
    _modelId = spec.id;
  }

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    embeddedInputs.add(text);
    if (shouldThrowOnEmbed) throw StateError('Simulated E5 failure');

    // Deterministic 384-d semantic mock vector where "السيارة" and "المركبة" share strong angle
    final vec = List<double>.filled(384, 0.0);
    if (text.contains('سيارة') || text.contains('مركبة')) {
      vec[0] = 0.9;
      vec[1] = 0.4;
    } else {
      vec[2] = 1.0;
    }
    final norm = sqrt(vec.fold<double>(0.0, (s, v) => s + v * v));
    return norm > 0 ? vec.map((v) => v / norm).toList() : vec;
  }

  @override
  Future<void> unload() async {
    _loaded = false;
    _modelId = null;
  }
}

class _FakeOcrEngine implements PdfOcrEngine {
  final Map<int, String> pageTextMap;
  final List<int> requestedPages = [];

  _FakeOcrEngine(this.pageTextMap);

  @override
  Future<Map<int, String>> extractTextForPages(
    File pdfFile,
    List<int> pageNumbers, {
    void Function(int completed, int total)? onPageProgress,
  }) async {
    requestedPages.addAll(pageNumbers);
    final out = <int, String>{};
    for (int i = 0; i < pageNumbers.length; i++) {
      final p = pageNumbers[i];
      if (pageTextMap.containsKey(p)) {
        out[p] = pageTextMap[p]!;
      }
      onPageProgress?.call(i + 1, pageNumbers.length);
    }
    return out;
  }
}

Future<void> _createDummyE5File(ModelManagerService manager) async {
  final file = File(await manager.getEmbeddingModelFilePath(ModelCatalog.e5SmallQ8));
  final raf = await file.open(mode: FileMode.write);
  await raf.writeString('GGUF');
  await raf.setPosition(22 * 1024 * 1024);
  await raf.writeByte(0);
  await raf.close();
}

Future<File> _createMixedPdf(Directory dir) async {
  final pdf = PdfDocument();
  // Page 1: Native selectable English/ASCII text
  final p1 = pdf.pages.add();
  p1.graphics.drawString(
    'Page 1 native digital text about computer networks and protocols.',
    PdfStandardFont(PdfFontFamily.helvetica, 12),
  );
  // Page 2: Blank/image-like page (no selectable text -> triggers OCR!)
  pdf.pages.add();

  final bytes = await pdf.save();
  pdf.dispose();
  final f = File('${dir.path}/mixed_test.pdf');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Multilingual E5-Small Embedding Service & Fallback', () {
    late Directory tempDir;
    late ModelManagerService manager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sadid_e5_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall methodCall) async => tempDir.path,
      );
      manager = ModelManagerService(dirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('Uses passage:/query: prefixes when E5 is installed and falls back safely when missing or failing', () async {
      final adapter = _FakeNeuralE5Adapter();
      final service = LocalEmbeddingService(modelManager: manager, neuralAdapter: adapter);

      // 1. Not downloaded -> uses hash fallback
      final hashVec = await service.embedQuery('السيارة');
      expect(hashVec.length, equals(384));
      expect(service.activeModelId, equals(LocalEmbeddingService.hashModelId));
      expect(adapter.embeddedInputs, isEmpty);

      // 2. Installed -> uses E5 with passage: and query: prefixes
      await _createDummyE5File(manager);
      final pVec = await service.embedPassage('السيارة وسيلة نقل');
      final qVec = await service.embedQuery('المركبة');
      expect(service.activeModelId, equals(ModelCatalog.e5SmallQ8.id));
      expect(adapter.embeddedInputs[0], startsWith('passage: '));
      expect(adapter.embeddedInputs[1], startsWith('query: '));

      // Cosine similarity between E5 vectors for السيارة and المركبة is 1.0 in our semantic mock
      double dot = 0.0;
      for (int i = 0; i < 384; i++) {
        dot += pVec[i] * qVec[i];
      }
      expect(dot, closeTo(1.0, 0.001));

      // 3. Error during E5 embed -> safely falls back to hash embedding without crashing
      adapter.shouldThrowOnEmbed = true;
      final fallbackVec = await service.embedQuery('السيارة');
      expect(fallbackVec.length, equals(384));
    });
  });

  group('Offline OCR Pipeline for Mixed & Scanned PDFs', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sadid_ocr_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall methodCall) async => tempDir.path,
      );
    });

    tearDown(() async {
      final db = await AppDatabase().database;
      await db.delete('documents', where: 'original_file_name = ?', whereArgs: ['mixed_test.pdf']);
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('Runs OCR only on scanned/empty pages of mixed PDF and preserves page numbers & chunks', () async {
      final pdfFile = await _createMixedPdf(tempDir);
      final fakeOcr = _FakeOcrEngine({
        2: 'نص مستخرج بالـ OCR من الصفحة الثانية: الشبكات العصبية والتعلم العميق.',
      });
      final docRepo = DocumentRepository();
      final vectorStore = LocalVectorStore();
      final embService = LocalEmbeddingService(
        modelManager: ModelManagerService(dirProvider: () async => tempDir),
        neuralAdapter: _FakeNeuralE5Adapter(),
      );

      final processor = DocumentProcessingService(
        docRepo: docRepo,
        storageService: LocalStorageService(),
        ocrEngine: fakeOcr,
        embeddingService: embService,
        vectorStore: vectorStore,
      );

      final doc = await processor.importDocument(pdfFile);
      await processor.processDocument(doc.id);

      // OCR was requested ONLY for page 2 (page 1 already had digital text!)
      expect(fakeOcr.requestedPages, equals([2]));

      final updatedDoc = await docRepo.getDocumentById(doc.id);
      expect(updatedDoc?.processingStatus, equals(ProcessingStatus.completed));
      expect(updatedDoc?.pageCount, equals(2));

      final pages = await docRepo.getPagesForDocument(doc.id);
      expect(pages.length, equals(2));
      expect(pages[0].extractionStatus, equals('success'));
      expect(pages[1].extractionStatus, equals('ocr_success'));
      expect(pages[1].extractedText, contains('الشبكات العصبية'));

      final chunks = await docRepo.getChunksForDocument(doc.id);
      expect(chunks.any((c) => c.pageStart == 2 && c.content.contains('الشبكات العصبية')), isTrue);
    });
  });
}
