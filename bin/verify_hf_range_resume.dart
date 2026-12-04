import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:rag_pdf_app/ai/llm/model_catalog.dart';

/// Pure Dart CLI probe for verifying live HuggingFace HTTP Range support
/// across all ModelCatalog URLs.
Future<void> main() async {
  final tempDir = await Directory.systemTemp.createTemp('sadid_hf_cli_');
  final client = http.Client();
  try {
    final urls = <String, String>{
      for (final s in ModelCatalog.all) s.id: s.downloadUrl,
      ModelCatalog.e5SmallQ8.id: ModelCatalog.e5SmallQ8.downloadUrl,
    };
    for (final entry in urls.entries) {
      final r1 = await _getRange(client, Uri.parse(entry.value), 0, 65535);
      final r2 = await _getRange(client, Uri.parse(entry.value), 65536, 131071);
      print('[${r1.status}/${r2.status}] ${entry.key} | Host=${r2.finalHost} | ETag=${r2.etag} | Range=${r2.contentRange}');
    }
  } finally {
    client.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  }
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
    final resp = await client.send(req);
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
