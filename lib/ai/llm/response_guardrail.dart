import '../../domain/contracts/contracts.dart';

/// Post-generation guardrail that verifies document page citations against
/// actually retrieved chunks and trims pathological repetition loops.
///
/// Note: This guardrail verifies structural citations and repetition only;
/// it does not claim to fact-check arbitrary world knowledge.
class ResponseGuardrail {
  static final RegExp _bracketPageRegex = RegExp(r'\[(?:صفحة|ص|page|p\.?)\s*[:.]?\s*(\d+)\]', caseSensitive: false);
  static final RegExp _inlinePageRegex = RegExp(r'(?:صفحة|page)\s+(\d+)', caseSensitive: false);

  static String sanitize({
    required String text,
    required Set<int> allowedPageNumbers,
    required ResponseMode responseMode,
  }) {
    var out = text.trim();
    if (out.isEmpty) return out;

    out = _collapseRepetition(out);
    out = _verifyPageCitations(
      out,
      allowedPageNumbers: allowedPageNumbers,
      responseMode: responseMode,
    );

    return out.trim();
  }

  static String _verifyPageCitations(
    String text, {
    required Set<int> allowedPageNumbers,
    required ResponseMode responseMode,
  }) {
    // In general mode or when no document pages were retrieved, strip any fabricated page tags.
    if (responseMode == ResponseMode.general ||
        responseMode == ResponseMode.notFoundInDocument ||
        allowedPageNumbers.isEmpty) {
      return text
          .replaceAll(_bracketPageRegex, '')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
    }

    var out = text.replaceAllMapped(_bracketPageRegex, (match) {
      final page = int.tryParse(match.group(1) ?? '');
      if (page != null && allowedPageNumbers.contains(page)) {
        return match.group(0)!;
      }
      return '';
    });

    out = out.replaceAllMapped(_inlinePageRegex, (match) {
      final page = int.tryParse(match.group(1) ?? '');
      if (page != null && allowedPageNumbers.contains(page)) {
        return match.group(0)!;
      }
      return '';
    });

    return out.replaceAll(RegExp(r' {2,}'), ' ').trim();
  }

  /// Collapses consecutive duplicate lines and runaway word/phrase repetition loops.
  static String _collapseRepetition(String text) {
    final lines = text.split('\n');
    final dedupedLines = <String>[];
    String? prevNorm;
    int repeatCount = 0;

    for (final line in lines) {
      final norm = line.trim();
      if (norm.isNotEmpty && norm == prevNorm) {
        repeatCount++;
        if (repeatCount >= 1) continue;
      } else {
        repeatCount = 0;
        prevNorm = norm;
      }
      dedupedLines.add(line);
    }

    var joined = dedupedLines.join('\n').trim();

    // Collapse immediate 4+ repetitions of the same short token (Arabic & Latin safe)
    joined = joined.replaceAllMapped(
      RegExp(r'(?:^|(?<=\s))(\S{2,25})(?:\s+\1){3,}(?=\s|$)'),
      (m) => m.group(1)!,
    );

    return joined;
  }
}
