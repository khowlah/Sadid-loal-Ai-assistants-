import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/sadeed_theme.dart';

/// Zero-dependency, RTL/LTR-aware Markdown renderer tailored for study reading.
/// Supports headings, paragraphs, bold/italic/inline-code, bullet & numbered lists,
/// blockquotes, horizontal dividers, tables, and fenced code blocks with copy.
class SadeedMarkdownView extends StatelessWidget {
  final String data;
  final Color? textColor;
  final double baseFontSize;

  const SadeedMarkdownView({
    super.key,
    required this.data,
    this.textColor,
    this.baseFontSize = 14.5,
  });

  static TextDirection detectDirection(String text) {
    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
    return hasArabic ? TextDirection.rtl : TextDirection.ltr;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return SelectableText(
        data,
        textDirection: detectDirection(data),
        style: TextStyle(
          color: textColor ?? SadeedColors.charcoal,
          fontSize: baseFontSize,
          height: 1.65,
        ),
      );
    }

    final children = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      children.add(_buildBlock(context, blocks[i]));
      if (i < blocks.length - 1) {
        children.add(const SizedBox(height: 8));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _buildBlock(BuildContext context, _MdBlock block) {
    final fg = textColor ?? SadeedColors.charcoal;

    switch (block) {
      case _MdHeading(:final level, :final text):
        final size = switch (level) {
          1 => baseFontSize + 4.5,
          2 => baseFontSize + 2.5,
          3 => baseFontSize + 1.2,
          _ => baseFontSize + 0.5,
        };
        return Padding(
          padding: EdgeInsets.only(top: level <= 2 ? 4 : 2, bottom: 2),
          child: SelectableText.rich(
            TextSpan(
              children: _parseInline(
                text,
                TextStyle(
                  color: SadeedColors.deepForestGreen,
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
            ),
            textDirection: detectDirection(text),
          ),
        );

      case _MdCodeBlock(:final language, :final code):
        return Container(
          decoration: BoxDecoration(
            color: SadeedColors.recessedIvory,
            borderRadius: BorderRadius.circular(SadeedRadii.md),
            border: Border.all(color: SadeedColors.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: const BoxDecoration(
                  color: SadeedColors.softSage,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(SadeedRadii.md - 1),
                  ),
                  border: Border(
                    bottom: BorderSide(color: SadeedColors.hairlineBorder),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      language.isEmpty ? 'code' : language,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: SadeedColors.deepForestGreen,
                        fontFamily: 'monospace',
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: code));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('تم نسخ الكود'),
                            duration: Duration(seconds: 1),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: SadeedColors.deepForestGreen,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'نسخ',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: SadeedColors.deepForestGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(12),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    code,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      height: 1.5,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdTable(:final headers, :final rows):
        return Container(
          decoration: BoxDecoration(
            color: SadeedColors.purePaper,
            borderRadius: BorderRadius.circular(SadeedRadii.md),
            border: Border.all(color: SadeedColors.hairlineBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: const TableBorder.symmetric(
                inside: BorderSide(color: SadeedColors.hairlineBorder, width: 1),
              ),
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: SadeedColors.softSage),
                  children: headers
                      .map(
                        (h) => Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          child: Text(
                            h,
                            textDirection: detectDirection(h),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: SadeedColors.deepForestGreen,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                ...rows.map(
                  (row) => TableRow(
                    children: List.generate(headers.length, (colIdx) {
                      final cell = colIdx < row.length ? row[colIdx] : '';
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: SelectableText.rich(
                          TextSpan(
                            children: _parseInline(
                              cell,
                              TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: fg,
                              ),
                            ),
                          ),
                          textDirection: detectDirection(cell),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        );

      case _MdListItem(:final marker, :final text, :final indent):
        final dir = detectDirection(text);
        return Directionality(
          textDirection: dir,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: 4.0 + (indent * 14.0),
              end: 2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
                  child: marker == '•'
                      ? Container(
                          margin: const EdgeInsets.only(top: 7),
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: SadeedColors.champagneGold,
                            shape: BoxShape.circle,
                          ),
                        )
                      : Text(
                          marker,
                          style: const TextStyle(
                            color: SadeedColors.deepForestGreen,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            height: 1.55,
                          ),
                        ),
                ),
                Expanded(
                  child: SelectableText.rich(
                    TextSpan(
                      children: _parseInline(
                        text,
                        TextStyle(
                          color: fg,
                          fontSize: baseFontSize,
                          height: 1.6,
                        ),
                      ),
                    ),
                    textDirection: dir,
                  ),
                ),
              ],
            ),
          ),
        );

      case _MdQuote(:final text):
        final dir = detectDirection(text);
        return Directionality(
          textDirection: dir,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: SadeedColors.champagneGoldTint,
              borderRadius: BorderRadiusDirectional.only(
                topEnd: Radius.circular(SadeedRadii.sm),
                bottomEnd: Radius.circular(SadeedRadii.sm),
              ),
              border: BorderDirectional(
                start: BorderSide(color: SadeedColors.champagneGold, width: 3),
              ),
            ),
            child: SelectableText.rich(
              TextSpan(
                children: _parseInline(
                  text,
                  TextStyle(
                    color: SadeedColors.charcoalSecondary,
                    fontSize: baseFontSize - 0.5,
                    height: 1.55,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              textDirection: dir,
            ),
          ),
        );

      case _MdDivider():
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Divider(color: SadeedColors.hairlineBorder, height: 1),
        );

      case _MdParagraph(:final text):
        final dir = detectDirection(text);
        return SelectableText.rich(
          TextSpan(
            children: _parseInline(
              text,
              TextStyle(
                color: fg,
                fontSize: baseFontSize,
                height: 1.65,
              ),
            ),
          ),
          textDirection: dir,
        );
    }
  }

  List<InlineSpan> _parseInline(String input, TextStyle baseStyle) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)');
    int lastEnd = 0;

    for (final match in pattern.allMatches(input)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: input.substring(lastEnd, match.start),
          style: baseStyle,
        ));
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`') && token.length >= 2) {
        spans.add(TextSpan(
          text: ' ${token.substring(1, token.length - 1)} ',
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (baseStyle.fontSize ?? 14) - 1.2,
            backgroundColor: SadeedColors.softSage,
            color: SadeedColors.deepForestDark,
          ),
        ));
      } else if (token.startsWith('**') && token.endsWith('**') && token.length >= 4) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: baseStyle.copyWith(fontWeight: FontWeight.w700),
        ));
      } else if (token.startsWith('*') && token.endsWith('*') && token.length >= 2) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else {
        spans.add(TextSpan(text: token, style: baseStyle));
      }
      lastEnd = match.end;
    }

    if (lastEnd < input.length) {
      spans.add(TextSpan(text: input.substring(lastEnd), style: baseStyle));
    }
    return spans;
  }

  List<_MdBlock> _parseBlocks(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_MdBlock>[];
    final paragraphBuf = <String>[];

    void flushParagraph() {
      if (paragraphBuf.isNotEmpty) {
        final joined = paragraphBuf.join('\n').trim();
        if (joined.isNotEmpty) {
          blocks.add(_MdParagraph(joined));
        }
        paragraphBuf.clear();
      }
    }

    int i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      // Blank line
      if (trimmed.isEmpty) {
        flushParagraph();
        i++;
        continue;
      }

      // Fenced code block
      if (trimmed.startsWith('```')) {
        flushParagraph();
        final lang = trimmed.substring(3).trim();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++; // skip closing fence
        blocks.add(_MdCodeBlock(lang, codeLines.join('\n')));
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const _MdDivider());
        i++;
        continue;
      }

      // Heading
      final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        flushParagraph();
        blocks.add(
          _MdHeading(headingMatch.group(1)!.length, headingMatch.group(2)!.trim()),
        );
        i++;
        continue;
      }

      // Markdown table (header line + separator line)
      if (trimmed.contains('|') && i + 1 < lines.length) {
        final nextTrimmed = lines[i + 1].trim();
        if (RegExp(r'^\|?(\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?$')
            .hasMatch(nextTrimmed)) {
          flushParagraph();
          final headers = _splitTableRow(trimmed);
          i += 2;
          final rows = <List<String>>[];
          while (i < lines.length && lines[i].trim().contains('|')) {
            final rowTrimmed = lines[i].trim();
            if (rowTrimmed.isEmpty) break;
            rows.add(_splitTableRow(rowTrimmed));
            i++;
          }
          if (headers.isNotEmpty) {
            blocks.add(_MdTable(headers, rows));
            continue;
          }
        }
      }

      // Blockquote
      if (trimmed.startsWith('>')) {
        flushParagraph();
        final quoteLines = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quoteLines.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(_MdQuote(quoteLines.join('\n')));
        continue;
      }

      // Bullet list
      final bulletMatch = RegExp(r'^(\s*)[-*•]\s+(.+)$').firstMatch(line);
      if (bulletMatch != null) {
        flushParagraph();
        final indent = (bulletMatch.group(1)?.length ?? 0) ~/ 2;
        blocks.add(_MdListItem('•', bulletMatch.group(2)!.trim(), indent));
        i++;
        continue;
      }

      // Numbered list
      final numMatch = RegExp(r'^(\s*)(\d+[.)])\s+(.+)$').firstMatch(line);
      if (numMatch != null) {
        flushParagraph();
        final indent = (numMatch.group(1)?.length ?? 0) ~/ 2;
        blocks.add(
          _MdListItem(numMatch.group(2)!, numMatch.group(3)!.trim(), indent),
        );
        i++;
        continue;
      }

      paragraphBuf.add(line);
      i++;
    }

    flushParagraph();
    return blocks;
  }

  List<String> _splitTableRow(String row) {
    var trimmed = row.trim();
    if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
    if (trimmed.endsWith('|')) trimmed = trimmed.substring(0, trimmed.length - 1);
    return trimmed.split('|').map((c) => c.trim()).toList();
  }
}

sealed class _MdBlock {
  const _MdBlock();
}

class _MdHeading extends _MdBlock {
  final int level;
  final String text;
  const _MdHeading(this.level, this.text);
}

class _MdParagraph extends _MdBlock {
  final String text;
  const _MdParagraph(this.text);
}

class _MdListItem extends _MdBlock {
  final String marker;
  final String text;
  final int indent;
  const _MdListItem(this.marker, this.text, this.indent);
}

class _MdQuote extends _MdBlock {
  final String text;
  const _MdQuote(this.text);
}

class _MdCodeBlock extends _MdBlock {
  final String language;
  final String code;
  const _MdCodeBlock(this.language, this.code);
}

class _MdTable extends _MdBlock {
  final List<String> headers;
  final List<List<String>> rows;
  const _MdTable(this.headers, this.rows);
}

class _MdDivider extends _MdBlock {
  const _MdDivider();
}
