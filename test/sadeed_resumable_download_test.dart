import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rag_pdf_app/ai/llm/local_llm_service.dart';
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';
import 'package:rag_pdf_app/ai/llm/on_device_llm_runtime.dart';

class _FakeLoadAdapter extends OnDeviceInferenceAdapter {
  bool _loaded = false;
  String? _id;

  @override
  bool get isLoaded => _loaded;

  @override
  String? get loadedModelId => _id;

  @override
  Future<void> loadModel(LocalModelSpec spec, String filePath, {required int threads}) async {
    _loaded = true;
    _id = spec.id;
  }

  @override
  Future<String> generateChat({
    required List<Map<String, String>> messages,
    required int maxTokens,
    required double temperature,
  }) async =>
      'ok';

  @override
  Future<void> unload() async {
    _loaded = false;
    _id = null;
  }
}

Uint8List _buildGgufPayload(int totalBytes, {int seed = 7}) {
  final bytes = Uint8List(totalBytes);
  // GGUF magic header
  bytes[0] = 0x47; // G
  bytes[1] = 0x47; // G
  bytes[2] = 0x55; // U
  bytes[3] = 0x46; // F
  for (int i = 4; i < totalBytes; i += 4096) {
    bytes[i] = (i + seed) & 0xFF;
  }
  return bytes;
}

LocalModelSpec _specForUrl(String id, String url, int totalBytes) {
  return LocalModelSpec(
    id: id,
    family: 'Test',
    shortLabel: id,
    displayName: 'Test $id',
    description: 'Test spec',
    fileName: '$id.gguf',
    downloadUrl: url,
    approxSizeMb: (totalBytes / (1024 * 1024)).round(),
    minRamGb: 2.0,
  );
}

void main() {
  group('ModelManagerService Resumable Downloads & Lifecycle', () {
    late Directory tempDir;
    late HttpServer server;
    late Uint8List payload;
    late String payloadSha256;

    // Configurable server behavior
    String currentEtag = '"etag-v1"';
    bool ignoreRangeReturn200 = false;
    int? dropAfterBytes;
    int? delayPerChunkMs;
    bool forceInvalidHeader = false;
    int requestCount = 0;
    final List<String?> receivedRanges = [];

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sadid_dl_test_');
      payload = _buildGgufPayload(51 * 1024 * 1024 + 777); // >50MB real GGUF threshold
      payloadSha256 = sha256.convert(payload).toString();

      currentEtag = '"etag-v1"';
      ignoreRangeReturn200 = false;
      dropAfterBytes = null;
      delayPerChunkMs = null;
      forceInvalidHeader = false;
      requestCount = 0;
      receivedRanges.clear();

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest req) async {
        requestCount++;
        final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
        receivedRanges.add(rangeHeader);

        if (req.uri.path == '/redirect') {
          req.response.statusCode = HttpStatus.found;
          req.response.headers.set(HttpHeaders.locationHeader, '/model.gguf');
          await req.response.close();
          return;
        }

        final data = forceInvalidHeader
            ? Uint8List.fromList(List<int>.filled(51 * 1024 * 1024, 65))
            : payload;

        if (rangeHeader != null && !ignoreRangeReturn200) {
          final m = RegExp(r'bytes=(\d+)-').firstMatch(rangeHeader);
          final start = int.parse(m!.group(1)!);
          if (start >= data.length) {
            req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            req.response.headers.set('content-range', 'bytes */${data.length}');
            req.response.headers.set('etag', currentEtag);
            await req.response.close();
            return;
          }

          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set('accept-ranges', 'bytes');
          req.response.headers.set('etag', currentEtag);
          req.response.headers.set('content-range', 'bytes $start-${data.length - 1}/${data.length}');
          req.response.contentLength = data.length - start;

          await _writeInChunks(
            req.response,
            data.sublist(start),
            dropAfterBytes: dropAfterBytes,
            delayMs: delayPerChunkMs,
          );
          return;
        }

        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set('accept-ranges', 'bytes');
        req.response.headers.set('etag', currentEtag);
        req.response.contentLength = data.length;
        await _writeInChunks(
          req.response,
          data,
          dropAfterBytes: dropAfterBytes,
          delayMs: delayPerChunkMs,
        );
      });
    });

    tearDown(() async {
      await server.close(force: true);
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('1. Complete download via redirect transitions to installed/active, loads, and unlocks other models', () async {
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'gemma_2_2b_q4',
        'http://127.0.0.1:${server.port}/redirect',
        payload.length,
      );

      double lastProgress = 0.0;
      final installedPath = await manager.downloadModel(
        spec,
        onProgress: (p, r, t) => lastProgress = p,
      );

      expect(lastProgress, equals(1.0));
      expect(await File(installedPath).exists(), isTrue);
      expect(await File('$installedPath.part').exists(), isFalse);
      expect(manager.activeDownloadModelId, isNull); // Lock released!
      expect(await manager.isModelDownloaded(spec), isTrue);

      final actualSha = await manager.computeChecksum(spec);
      expect(actualSha, equals(payloadSha256));

      // Verify model can be loaded and activated cleanly
      final llm = LocalLLMService(modelManager: manager, adapter: _FakeLoadAdapter());
      expect(await llm.ensureModelLoaded(overrideSpec: spec), isTrue);
      expect(llm.isModelLoaded, isTrue);

      // Verify a second model can be downloaded immediately after
      final spec2 = _specForUrl(
        'qwen2_5_0_5b_q4',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );
      final path2 = await manager.downloadModel(spec2, autoActivate: false);
      expect(await File(path2).exists(), isTrue);
    });

    test('2. Invalid GGUF header fails verification and releases download lock', () async {
      forceInvalidHeader = true;
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'bad_model',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );

      await expectLater(manager.downloadModel(spec), throwsException);
      expect(manager.activeDownloadModelId, isNull);
      expect(await manager.isModelDownloaded(spec), isFalse);
    });

    test('3. Mid-stream network drop preserves .part and resumes via HTTP 206 without data duplication', () async {
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'gemma_2_2b_q4',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );

      // Drop connection after ~5 MB (4 retries * 5 MB = 20 MB < 51 MB so retries exhaust cleanly)
      dropAfterBytes = 5 * 1024 * 1024;
      await expectLater(manager.downloadModel(spec), throwsException);

      // Lock must be released and `.part` preserved!
      expect(manager.activeDownloadModelId, isNull);
      final targetPath = await manager.getModelFilePath(spec);
      final partFile = File('$targetPath.part');
      expect(await partFile.exists(), isTrue);
      expect(await partFile.length(), greaterThan(0));

      // Simulate app restart with a brand new ModelManagerService instance!
      final managerAfterRestart = ModelManagerService(dirProvider: () async => tempDir);
      final snap = await managerAfterRestart.getReconciledSnapshot(
        modelId: spec.id,
        url: spec.downloadUrl,
        targetPath: targetPath,
        fallbackTotalBytes: payload.length,
      );
      expect(snap, isNotNull);
      expect(snap!.downloadedBytes, equals(await partFile.length()));

      // Restore stable network and resume!
      dropAfterBytes = null;
      final finalPath = await managerAfterRestart.downloadModel(spec);
      expect(await File(finalPath).length(), equals(payload.length));
      expect(sha256.convert(await File(finalPath).readAsBytes()).toString(), equals(payloadSha256));
      expect(receivedRanges.any((r) => r != null && r.startsWith('bytes=')), isTrue);
    });

    test('4. Manual Pause & Cancel preserve .part and allow Resume after app restart', () async {
      delayPerChunkMs = 15;
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'llama_3_2_1b_q4',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );

      final dlFuture = manager.downloadModel(
        spec,
        onProgress: (p, r, t) {
          if (r >= 2 * 1024 * 1024) {
            manager.pauseDownload(spec.id);
          }
        },
      );

      await expectLater(dlFuture, throwsA(isA<DownloadAbortedException>()));
      expect(manager.activeDownloadModelId, isNull);

      final targetPath = await manager.getModelFilePath(spec);
      final partLen = await File('$targetPath.part').length();
      expect(partLen, greaterThanOrEqualTo(2 * 1024 * 1024));

      // Reconcile on fresh instance (simulates app/phone restart)
      final restarted = ModelManagerService(dirProvider: () async => tempDir);
      final snap = await restarted.getReconciledSnapshot(
        modelId: spec.id,
        url: spec.downloadUrl,
        targetPath: targetPath,
        fallbackTotalBytes: payload.length,
      );
      expect(snap?.state, equals(ModelLifecycleState.paused));

      // Resume to completion
      delayPerChunkMs = null;
      final donePath = await restarted.downloadModel(spec);
      expect(await File(donePath).length(), equals(payload.length));
      expect(sha256.convert(await File(donePath).readAsBytes()).toString(), equals(payloadSha256));
    });

    test('5. Server ignoring Range (200 OK) does not append or corrupt file', () async {
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'no_range_model',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );

      // Pre-populate a 10MB `.part` file
      final targetPath = await manager.getModelFilePath(spec);
      final partFile = File('$targetPath.part');
      await partFile.writeAsBytes(payload.sublist(0, 10 * 1024 * 1024));

      ignoreRangeReturn200 = true;
      final finalPath = await manager.downloadModel(spec);
      expect(await File(finalPath).length(), equals(payload.length));
      expect(sha256.convert(await File(finalPath).readAsBytes()).toString(), equals(payloadSha256));
    });

    test('6. Handles 416 Range Not Satisfiable (both already-complete and oversized-corrupt)', () async {
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'r416_model',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );
      final targetPath = await manager.getModelFilePath(spec);
      final partFile = File('$targetPath.part');

      // 6a: Exact full size in .part -> server returns 416 with */total -> verifies & installs
      await partFile.writeAsBytes(payload);
      final pathA = await manager.downloadModel(spec);
      expect(await File(pathA).length(), equals(payload.length));
      await manager.deleteModel(spec.id);

      // 6b: Oversized corrupt .part -> server returns 416 -> deletes corrupt & restarts cleanly
      await partFile.writeAsBytes(Uint8List(payload.length + 5000));
      final pathB = await manager.downloadModel(spec);
      expect(await File(pathB).length(), equals(payload.length));
      expect(sha256.convert(await File(pathB).readAsBytes()).toString(), equals(payloadSha256));
    });

    test('7. ETag mismatch on resume discards stale .part and downloads new version cleanly', () async {
      final manager = ModelManagerService(dirProvider: () async => tempDir);
      final spec = _specForUrl(
        'etag_model',
        'http://127.0.0.1:${server.port}/model.gguf',
        payload.length,
      );

      dropAfterBytes = 5 * 1024 * 1024;
      await expectLater(manager.downloadModel(spec), throwsException);

      // Change server ETag + payload seed before resuming
      currentEtag = '"etag-v2"';
      final v2Payload = _buildGgufPayload(payload.length, seed: 99);
      final v2Sha = sha256.convert(v2Payload).toString();
      payload = v2Payload;
      dropAfterBytes = null;

      final finalPath = await manager.downloadModel(spec);
      expect(sha256.convert(await File(finalPath).readAsBytes()).toString(), equals(v2Sha));
    });
  });
}

Future<void> _writeInChunks(
  HttpResponse response,
  Uint8List data, {
  int? dropAfterBytes,
  int? delayMs,
}) async {
  const chunkSize = 1024 * 1024; // 1 MB chunks
  int written = 0;
  while (written < data.length) {
    final end = (written + chunkSize < data.length) ? written + chunkSize : data.length;
    response.add(data.sublist(written, end));
    await response.flush();
    written = end;

    if (dropAfterBytes != null && written >= dropAfterBytes) {
      // Close response early before Content-Length is fulfilled to simulate mid-stream TCP drop!
      try {
        await response.close();
      } catch (_) {
        // Ignore server-side Content-Length mismatch exception on simulated abrupt close.
      }
      return;
    }
    if (delayMs != null) {
      await Future<void>.delayed(Duration(milliseconds: delayMs));
    }
  }
  await response.close();
}
