import '../../core/utils/arabic_text_normalizer.dart';

class ChunkData {
  final String content;
  final int pageStart;
  final int pageEnd;
  final String? pageId;

  ChunkData({
    required this.content,
    required this.pageStart,
    required this.pageEnd,
    this.pageId,
  });
}

class TextChunker {
  final int chunkSize;
  final int chunkOverlap;

  const TextChunker({
    this.chunkSize = 500,
    this.chunkOverlap = 100,
  });

  /// Chunks text page-by-page while respecting Arabic sentence boundaries,
  /// headings, lists, and whole-word overlap.
  List<ChunkData> chunkPages(List<Map<String, dynamic>> pages) {
    final List<ChunkData> allChunks = [];

    for (final page in pages) {
      final int pageNumber = page['pageNumber'] as int;
      final String pageId = page['pageId'] as String;
      final String text = ArabicTextNormalizer.fix((page['text'] as String).trim());

      if (text.isEmpty) continue;

      if (text.length <= chunkSize) {
        allChunks.add(ChunkData(
          content: text,
          pageStart: pageNumber,
          pageEnd: pageNumber,
          pageId: pageId,
        ));
        continue;
      }

      final segments = _splitIntoSegments(text);
      String currentChunk = '';

      for (final segment in segments) {
        final isHeading = _looksLikeHeading(segment);

        // If adding the segment exceeds chunkSize (and we already have substantial content)
        // start a new chunk, but avoid splitting right after a short heading so the heading stays with its explanation.
        final currentIsJustShortHeading = currentChunk.trim().length <= 65 && _looksLikeHeading(currentChunk.trim());

        if ((currentChunk.length + segment.length) > chunkSize &&
            currentChunk.isNotEmpty &&
            !currentIsJustShortHeading) {
          allChunks.add(ChunkData(
            content: currentChunk.trim(),
            pageStart: pageNumber,
            pageEnd: pageNumber,
            pageId: pageId,
          ));

          // Preserve whole-word overlap from tail of previous chunk (unless new segment is a clear section heading)
          if (!isHeading && currentChunk.length > chunkOverlap) {
            final rawTail = currentChunk.substring(currentChunk.length - chunkOverlap);
            final spaceIdx = rawTail.indexOf(' ');
            currentChunk = (spaceIdx != -1 && spaceIdx + 1 < rawTail.length)
                ? rawTail.substring(spaceIdx + 1).trim()
                : '';
          } else {
            currentChunk = '';
          }
        }
        currentChunk += (currentChunk.isEmpty ? '' : (isHeading ? '\n' : ' ')) + segment;
      }

      if (currentChunk.trim().isNotEmpty) {
        allChunks.add(ChunkData(
          content: currentChunk.trim(),
          pageStart: pageNumber,
          pageEnd: pageNumber,
          pageId: pageId,
        ));
      }
    }

    return allChunks;
  }

  bool _looksLikeHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.length > 80) return false;
    if (trimmed.endsWith(':') || trimmed.endsWith('：')) return true;
    return RegExp(r'^(?:الفصل|الوحدة|الدرس|المبحث|المحور|Chapter|Section|Unit)\b').hasMatch(trimmed);
  }

  List<String> _splitIntoSegments(String text) {
    final lines = text.split(RegExp(r'\n+'));
    final List<String> segments = [];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      // Split by Arabic and English sentence terminators while keeping numbered lists coherent
      final sentences = trimmed.split(RegExp(r'(?<=[.!?؟])\s+'));
      for (final s in sentences) {
        final st = s.trim();
        if (st.isNotEmpty) segments.add(st);
      }
    }

    return segments.isNotEmpty ? segments : [text];
  }
}
