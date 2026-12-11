import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

class MarkdownBlocksView extends StatelessWidget {
  final String content;
  final double baseFontSize;

  const MarkdownBlocksView({
    super.key,
    required this.content,
    this.baseFontSize = 13,
  });

  @override
  Widget build(BuildContext context) {
    final blocks = _parseMarkdownBlocks(content);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in blocks) _renderBlock(context, block),
      ],
    );
  }

  Widget _renderBlock(BuildContext context, _MdBlock block) {
    final rx = context.rx;
    switch (block.type) {
      case _MdBlockType.heading:
        final size = switch (block.level) {
          1 => baseFontSize + 6.0,
          2 => baseFontSize + 3.5,
          3 => baseFontSize + 1.5,
          _ => baseFontSize + 0.5,
        };
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text(
            block.text,
            style: AppTheme.headerStyle(fontSize: size, color: rx.textPrimary),
          ),
        );
      case _MdBlockType.divider:
        return Divider(height: 24, color: rx.border);
      case _MdBlockType.image:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  decoration: BoxDecoration(
                    color: rx.card,
                    border: Border.all(color: rx.border),
                  ),
                  child: CachedNetImage(
                    url: block.url ?? '',
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: Icon(Icons.broken_image_outlined,
                            color: rx.textMuted),
                      ),
                    ),
                  ),
                ),
              ),
              if (block.text.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  block.text,
                  style: TextStyle(fontSize: 11, color: rx.textMuted),
                ),
              ],
            ],
          ),
        );
      case _MdBlockType.quote:
        final accent = block.alert == 'warning'
            ? rx.warning
            : block.alert == 'note'
                ? rx.success
                : rx.accent;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.25)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: accent, width: 3.5)),
              ),
              child: _RichInlineText(
                block.text,
                baseStyle: TextStyle(
                  fontSize: baseFontSize - 0.5,
                  height: 1.5,
                  color: rx.textPrimary,
                ),
              ),
            ),
          ),
        );
      case _MdBlockType.code:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: rx.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: rx.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: rx.surface,
                    border: Border(bottom: BorderSide(color: rx.border)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        (block.language ?? 'code').toUpperCase(),
                        style: TextStyle(
                          fontFamily: AppTheme.monoFont,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: rx.textMuted,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: block.text));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Code copied')),
                          );
                        },
                        child: Row(
                          children: [
                            Icon(Icons.copy_rounded,
                                size: 13, color: rx.textSecondary),
                            const SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: rx.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    block.text,
                    style: TextStyle(
                      fontFamily: AppTheme.monoFont,
                      fontSize: 12,
                      height: 1.5,
                      color: context.isDark
                          ? AppTheme.accentCyan
                          : const Color(0xFF0B57D0),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      case _MdBlockType.list:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < block.items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          block.ordered ? '${i + 1}.' : '•',
                          style: TextStyle(
                            fontSize: baseFontSize - 0.5,
                            fontWeight: FontWeight.bold,
                            color: rx.accent,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _RichInlineText(
                          block.items[i],
                          baseStyle: TextStyle(
                            fontSize: baseFontSize - 0.5,
                            height: 1.5,
                            color: rx.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      case _MdBlockType.table:
        if (block.rows.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: rx.border),
            color: rx.surface,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder.symmetric(
                  inside: BorderSide(color: rx.border),
                ),
                children: [
                  TableRow(
                    decoration: BoxDecoration(color: rx.card),
                    children: block.headers
                        .map(
                          (h) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 9),
                            child: Text(
                              h,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  for (final r in block.rows)
                    TableRow(
                      children: [
                        for (var c = 0; c < block.headers.length; c++)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            child: Text(
                              c < r.length ? r[c] : '',
                              style: TextStyle(
                                fontSize: 12,
                                color: rx.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      case _MdBlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _RichInlineText(
            block.text,
            baseStyle: TextStyle(
              fontSize: baseFontSize,
              height: 1.55,
              color: rx.textSecondary,
            ),
          ),
        );
    }
  }
}

class _RichInlineText extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;

  const _RichInlineText(this.text, {required this.baseStyle});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final spans = <InlineSpan>[];
    final tokenRe = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\[([^\]]+)\]\(([^)]+)\))');
    var idx = 0;

    for (final m in tokenRe.allMatches(text)) {
      if (m.start > idx) {
        spans.add(TextSpan(text: text.substring(idx, m.start)));
      }
      final full = m.group(0)!;
      if (full.startsWith('**') && full.endsWith('**')) {
        spans.add(TextSpan(
          text: full.substring(2, full.length - 2),
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w700,
            color: rx.textPrimary,
          ),
        ));
      } else if (full.startsWith('`') && full.endsWith('`')) {
        spans.add(TextSpan(
          text: ' ${full.substring(1, full.length - 1)} ',
          style: baseStyle.copyWith(
            fontFamily: AppTheme.monoFont,
            fontSize: (baseStyle.fontSize ?? 13) - 1,
            backgroundColor: rx.card,
            color: rx.textPrimary,
          ),
        ));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(
          text: m.group(2),
          style: baseStyle.copyWith(
            color: rx.accent,
            decoration: TextDecoration.underline,
            decorationColor: rx.accent,
          ),
        ));
      }
      idx = m.end;
    }

    if (idx < text.length) {
      spans.add(TextSpan(text: text.substring(idx)));
    }

    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}

enum _MdBlockType {
  heading,
  paragraph,
  code,
  quote,
  list,
  image,
  table,
  divider,
}

class _MdBlock {
  final _MdBlockType type;
  final int level;
  final String text;
  final String? language;
  final String? url;
  final String? alert;
  final bool ordered;
  final List<String> items;
  final List<String> headers;
  final List<List<String>> rows;

  const _MdBlock({
    required this.type,
    this.level = 1,
    this.text = '',
    this.language,
    this.url,
    this.alert,
    this.ordered = false,
    this.items = const [],
    this.headers = const [],
    this.rows = const [],
  });
}

List<_MdBlock> _parseMarkdownBlocks(String raw) {
  final lines = raw.split('\n');
  final blocks = <_MdBlock>[];
  var i = 0;

  while (i < lines.length) {
    final trimmed = lines[i].trim();
    if (trimmed.isEmpty) {
      i++;
      continue;
    }

    if (trimmed.startsWith('```')) {
      final lang = trimmed.substring(3).trim();
      final buf = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        buf.add(lines[i]);
        i++;
      }
      blocks.add(_MdBlock(
        type: _MdBlockType.code,
        language: lang.isEmpty ? 'code' : lang,
        text: buf.join('\n'),
      ));
      i++;
      continue;
    }

    if (RegExp(r'^(---|___|\*\*\*)$').hasMatch(trimmed)) {
      blocks.add(const _MdBlock(type: _MdBlockType.divider));
      i++;
      continue;
    }

    if (trimmed.startsWith('|') && trimmed.endsWith('|')) {
      final tLines = <String>[];
      while (i < lines.length &&
          lines[i].trim().startsWith('|') &&
          lines[i].trim().endsWith('|')) {
        tLines.add(lines[i].trim());
        i++;
      }
      if (tLines.length >= 2) {
        List<String> splitRow(String row) => row
            .substring(1, row.length - 1)
            .split('|')
            .map((e) => e.trim())
            .toList();
        final headers = splitRow(tLines.first);
        final rows = <List<String>>[];
        for (var r = 1; r < tLines.length; r++) {
          if (r == 1 && RegExp(r'^[\s|:\-]+$').hasMatch(tLines[r])) continue;
          rows.add(splitRow(tLines[r]));
        }
        blocks.add(_MdBlock(
          type: _MdBlockType.table,
          headers: headers,
          rows: rows,
        ));
        continue;
      }
    }

    final hMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
    if (hMatch != null) {
      blocks.add(_MdBlock(
        type: _MdBlockType.heading,
        level: hMatch.group(1)!.length,
        text: hMatch.group(2)!.trim(),
      ));
      i++;
      continue;
    }

    final imgMatch = RegExp(r'^!\[(.*?)\]\((.*?)\)$').firstMatch(trimmed);
    if (imgMatch != null) {
      blocks.add(_MdBlock(
        type: _MdBlockType.image,
        text: imgMatch.group(1) ?? '',
        url: imgMatch.group(2) ?? '',
      ));
      i++;
      continue;
    }

    if (trimmed.startsWith('>')) {
      final q = <String>[];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        q.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
        i++;
      }
      final joined = q.join('\n');
      String? alert;
      if (joined.contains('WARNING') || joined.contains('CAUTION')) {
        alert = 'warning';
      } else if (joined.contains('NOTE') || joined.contains('SYSTEM')) {
        alert = 'note';
      }
      blocks.add(_MdBlock(type: _MdBlockType.quote, text: joined, alert: alert));
      continue;
    }

    if (RegExp(r'^(\-|\*)\s+').hasMatch(trimmed)) {
      final items = <String>[];
      while (i < lines.length &&
          RegExp(r'^(\-|\*)\s+').hasMatch(lines[i].trim())) {
        items.add(lines[i].trim().replaceFirst(RegExp(r'^(\-|\*)\s+'), ''));
        i++;
      }
      blocks.add(_MdBlock(type: _MdBlockType.list, items: items));
      continue;
    }

    if (RegExp(r'^\d+\.\s+').hasMatch(trimmed)) {
      final items = <String>[];
      while (i < lines.length &&
          RegExp(r'^\d+\.\s+').hasMatch(lines[i].trim())) {
        items.add(lines[i].trim().replaceFirst(RegExp(r'^\d+\.\s+'), ''));
        i++;
      }
      blocks.add(_MdBlock(
        type: _MdBlockType.list,
        ordered: true,
        items: items,
      ));
      continue;
    }

    final pLines = <String>[];
    while (i < lines.length) {
      final cur = lines[i].trim();
      if (cur.isEmpty ||
          cur.startsWith('#') ||
          cur.startsWith('```') ||
          cur.startsWith('>') ||
          cur.startsWith('|') ||
          RegExp(r'^(---|___|\*\*\*|(\-|\*)\s+|\d+\.\s+|!\[)').hasMatch(cur)) {
        break;
      }
      pLines.add(cur);
      i++;
    }
    if (pLines.isNotEmpty) {
      blocks.add(_MdBlock(
        type: _MdBlockType.paragraph,
        text: pLines.join(' '),
      ));
    }
  }

  return blocks;
}

