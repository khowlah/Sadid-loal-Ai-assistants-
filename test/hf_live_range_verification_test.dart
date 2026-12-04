@Tags(['live_network'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';
import 'package:rag_pdf_app/ai/llm/model_manager_service.dart';

void main() {
  group('Live HuggingFace ModelCatalog HTTP Range & Resume Verification', () {
    test('All ModelCatalog URLs support redirects + HTTP 206 Range + ETag + Content-Range', () async {
      final client = http.Client();
      final tempDir = await Directory.systemTemp.createTemp('sadid_hf_range_');
      try {
        final urls = <String, String>{
          for (final s in ModelCatalog.all) s.id: s.downloadUrl,
          ModelCatalog.e5SmallQ8.id: ModelCatalog.e5SmallQ8.downloadUrl,
        };

        for (final entry in urls.entries) {
          final r1 = await _getRange(client, Uri.parse(entry.value), 0, 65535);
          final partFile = File('${tempDir.path}/${entry.key}.part');
          await partFile.writeAsBytes(r1.bytes, flush: true);

          final startByte = await partFile.length();
          final r2 = await _getRange(client, Uri.parse(entry.value), startByte, startByte + 65535);

          expect(r1.status, equals(206), reason: '${entry.key} first range should return 206');
          expect(r2.status, equals(206), reason: '${entry.key} resumed range should return 206');
          expect(r1.etag, isNotNull);
          expect(r2.etag, equals(r1.etag));
          expect(r2.contentRange, startsWith('bytes 65536-131071/'));

          final sink = partFile.openWrite(mode: FileMode.append);
          sink.add(r2.bytes);
          await sink.flush();
          await sink.close();

          final combined = await partFile.readAsBytes();
          expect(combined.length, equals(131072));
          expect(String.fromCharCodes(combined.sublist(0, 4)), equals('GGUF'));
        }
      } finally {
        client.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('Live ModelManagerService pauses and resumes real HuggingFace download across restart', () async {
      final tempDir = await Directory.systemTemp.createTemp('sadid_hf_mm_');
      try {
        const spec = ModelCatalog.qwen05B;
        final manager1 = ModelManagerService(dirProvider: () async => tempDir);

        // Phase 1: Download >= 256 KB from HuggingFace, then pause
        bool paused1 = false;
        await expectLater(
          manager1.downloadModel(
            spec,
            onProgress: (p, received, total) {
              if (!paused1 && received >= 256 * 1024) {
                paused1 = true;
                manager1.pauseDownload(spec.id);
              }
            },
          ),
          throwsA(isA<DownloadAbortedException>()),
        );

        final targetPath = await manager1.getModelFilePath(spec);
        final partFile = File('$targetPath.part');
        expect(await partFile.exists(), isTrue);
        final bytesAfterPhase1 = await partFile.length();
        expect(bytesAfterPhase1, greaterThanOrEqualTo(256 * 1024));

        // Phase 2: Fresh ModelManagerService (simulates app restart) reconciles and resumes from bytesAfterPhase1
        final manager2 = ModelManagerService(dirProvider: () async => tempDir);
        final snap = await manager2.getReconciledSnapshot(
          modelId: spec.id,
          url: spec.downloadUrl,
          targetPath: targetPath,
          fallbackTotalBytes: spec.approxSizeMb * 1024 * 1024,
        );
        expect(snap?.state, equals(ModelLifecycleState.paused));
        expect(snap?.downloadedBytes, equals(bytesAfterPhase1));
        expect(snap?.etag, isNotNull);

        bool paused2 = false;
        await expectLater(
          manager2.downloadModel(
            spec,
            onProgress: (p, received, total) {
              if (!paused2 && received >= bytesAfterPhase1 + 256 * 1024) {
                paused2 = true;
                manager2.pauseDownload(spec.id);
              }
            },
          ),
          throwsA(isA<DownloadAbortedException>()),
        );

        final bytesAfterPhase2 = await partFile.length();
        expect(bytesAfterPhase2, greaterThanOrEqualTo(bytesAfterPhase1 + 256 * 1024));
        final header = await partFile.openRead(0, 4).first;
        expect(String.fromCharCodes(header), equals('GGUF'));
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}

Future<({int status, String finalHost, String? etag, String? contentRange, Uint8List bytes})> _getRange(
  http.Client client,
  Uri initialUri,
  int start,
  int end,
) async {
  var uri = initialUri;
  for (int hop = 0; hop < 6; hop++) {
    final req = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Range'] = 'bytes=$start-$end';
    final resp = await client.send(req).timeout(const Duration(seconds: 20));
    if (resp.statusCode == 301 || resp.statusCode == 302 || resp.statusCode == 307 || resp.statusCode == 308) {
      final loc = resp.headers['location']!;
      await resp.stream.drain<void>();
      uri = uri.resolve(loc);
      continue;
    }
    final data = await resp.stream.toBytes();
    return (
      status: resp.statusCode,
      finalHost: uri.host,
      etag: resp.headers['etag'],
      contentRange: resp.headers['content-range'],
      bytes: data,
    );
  }
  throw Exception('Too many redirects');
}
