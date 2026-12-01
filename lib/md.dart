import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart' show Math, MathStyle;
import 'theme.dart';

enum MdKind {
  heading,
  paragraph,
  bullet,
  numbered,
  quote,
  code,
  rule,
  table,
  math,
}

class MdBlock {
  final MdKind kind;
  final String text;
  final int level; // عنوان: المستوى، رقمية: الرقم، معادلة: 1 كاملة / 0 ناقصة
  final String lang;
  final List<List<String>> rows;
  final List<String> aligns;
  const MdBlock(
    this.kind, {
    this.text = '',
    this.level = 0,
    this.lang = '',
    this.rows = const <List<String>>[],
    this.aligns = const <String>[],
  });
}

final RegExp _sepRe = RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$');
final RegExp _headRe = RegExp(r'^(#{1,6})\s+(.*)$');
final RegExp _ruleRe = RegExp(r'^(-{3,}|\*{3,}|_{3,})$');
final RegExp _bulletRe = RegExp(r'^[-*•]\s+(.*)$');
final RegExp _numRe = RegExp(r'^(\d+)[.)]\s+(.*)$');

bool _isSeparator(String s) => s.contains('|') && _sepRe.hasMatch(s);

List<String> _splitRow(String r) {
  var s = r.trim().replaceAll(r'\|', '\u0001');
  if (s.startsWith('|')) s = s.substring(1);
  if (s.endsWith('|')) s = s.substring(0, s.length - 1);
  return s.split('|').map((c) => c.replaceAll('\u0001', '|').trim()).toList();
}

String _alignOf(String c) {
  final t = c.trim();
  if (t.startsWith(':') && t.endsWith(':')) return 'center';
  if (t.endsWith(':')) return 'end';
  return 'start';
}

/// بيحوّل نص Markdown لكتل (بيتحمل النص الناقص أثناء البث)
List<MdBlock> parseMarkdown(String src) {
  final lines = src.replaceAll('\r\n', '\n').split('\n');
  final out = <MdBlock>[];
  final para = <String>[];

  void flush() {
    if (para.isNotEmpty) {
      out.add(MdBlock(MdKind.paragraph, text: para.join('\n')));
      para.clear();
    }
  }

  var i = 0;
  while (i < lines.length) {
    final raw = lines[i];
    final t = raw.trim();

    if (t.startsWith('```')) {
      flush();
      final lang = t.substring(3).trim();
      final buf = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        buf.add(lines[i]);
        i++;
      }
      i++;
      out.add(MdBlock(MdKind.code, text: buf.join('\n'), lang: lang));
      continue;
    }

    if (t.isEmpty) {
      flush();
      i++;
      continue;
    }

    // معادلة مستقلة: $$ ... $$ أو \[ ... \]
    if (t.startsWith(r'$$') || t.startsWith(r'\[')) {
      final dollar = t.startsWith(r'$$');
      final open = dollar ? r'$$' : r'\[';
      final close = dollar ? r'$$' : r'\]';
      final first = t.substring(open.length);
      final ci = first.indexOf(close);
      if (ci >= 0) {
        if (first.substring(ci + close.length).trim().isEmpty) {
          flush();
          out.add(MdBlock(MdKind.math,
              text: first.substring(0, ci).trim(), level: 1));
          i++;
          continue;
        }
        // في نص بعد الإغلاق: بتنعرض داخل الفقرة
      } else {
        flush();
        final buf = <String>[];
        if (first.trim().isNotEmpty) buf.add(first.trim());
        var j = i + 1;
        var closed = false;
        while (j < lines.length) {
          final ln = lines[j];
          final k = ln.indexOf(close);
          if (k >= 0) {
            final before = ln.substring(0, k).trim();
            if (before.isNotEmpty) buf.add(before);
            closed = true;
            j++;
            break;
          }
          buf.add(ln.trim());
          j++;
        }
        out.add(MdBlock(MdKind.math,
            text: buf.join('\n'), level: closed ? 1 : 0));
        i = j;
        continue;
      }
    }

    if (t.contains('|') && i + 1 < lines.length && _isSeparator(lines[i + 1])) {
      flush();
      final header = _splitRow(t);
      final aligns = _splitRow(lines[i + 1]).map(_alignOf).toList();
      final rows = <List<String>>[header];
      i += 2;
      while (i < lines.length &&
          lines[i].trim().isNotEmpty &&
          lines[i].contains('|')) {
        rows.add(_splitRow(lines[i]));
        i++;
      }
      out.add(MdBlock(MdKind.table, rows: rows, aligns: aligns));
      continue;
    }

    final h = _headRe.firstMatch(t);
    if (h != null) {
      flush();
      out.add(MdBlock(MdKind.heading,
          text: h.group(2)!, level: h.group(1)!.length));
      i++;
      continue;
    }

    if (_ruleRe.hasMatch(t)) {
      flush();
      out.add(const MdBlock(MdKind.rule));
      i++;
      continue;
    }

    if (t.startsWith('>')) {
      flush();
      out.add(MdBlock(MdKind.quote,
          text: t.replaceFirst(RegExp(r'^>\s?'), '')));
      i++;
      continue;
    }

    final b = _bulletRe.firstMatch(t);
    if (b != null) {
      flush();
      final lead = raw.length - raw.trimLeft().length;
      final lvl = (lead ~/ 2) > 4 ? 4 : (lead ~/ 2);
      out.add(MdBlock(MdKind.bullet, text: b.group(1)!, level: lvl));
      i++;
      continue;
    }

    final n = _numRe.firstMatch(t);
    if (n != null) {
      flush();
      out.add(MdBlock(MdKind.numbered,
          text: n.group(2)!, level: int.parse(n.group(1)!)));
      i++;
      continue;
    }

    para.add(t);
    i++;
  }
  flush();
  return out;
}

final RegExp _inlineRe = RegExp(
  r'(`[^`\n]+`)' // 1 كود
  r'|(\$\$[^$\n]+?\$\$)' // 2 معادلة $$..$$ داخل السطر
  r'|(\\\([^\n]+?\\\))' // 3 معادلة \( .. \)
  r'|(\$[^\s$](?:[^$\n]*?[^\s$])?\$)' // 4 معادلة $..$
  r'|(\*\*[^*\n]+?\*\*)' // 5 عريض
  r'|(__[^_\n]+?__)' // 6 عريض
  r'|(~~[^~\n]+?~~)' // 7 مشطوب
  r'|(\[[^\]\n]+\]\([^)\n]+\))' // 8 رابط
  r'|(\*[^*\s][^*\n]*?\*)' // 9 مائل
  r'|((?:[A-Za-z0-9]+|\([^()\n]{1,24}\))\^(?:\{[^}\n]+\}|-?[A-Za-z0-9]+))', // 10 x^2
);

Widget _texError(String tex, NoonColors c, TextStyle base) => Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        tex,
        style: base.copyWith(
          fontFamily: 'monospace',
          color: c.gold,
          fontSize: (base.fontSize ?? 15) - 1,
        ),
      ),
    );

InlineSpan _inlineMath(String tex, TextStyle base, NoonColors c) {
  final fs = (base.fontSize ?? 15) * 1.1;
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Math.tex(
          tex.trim(),
          mathStyle: MathStyle.text,
          textStyle: TextStyle(fontSize: fs, color: base.color ?? c.text),
          onErrorFallback: (err) => _texError(tex, c, base),
        ),
      ),
    ),
  );
}

/// تنسيق داخل السطر: عريض، مائل، كود، مشطوب، روابط، ومعادلات
List<InlineSpan> inlineSpans(String s, TextStyle base, NoonColors c,
    [int depth = 0]) {
  if (depth > 3) return [TextSpan(text: s, style: base)];
  final out = <InlineSpan>[];
  var pos = 0;
  for (final m in _inlineRe.allMatches(s)) {
    if (m.start > pos) {
      out.add(TextSpan(text: s.substring(pos, m.start), style: base));
    }
    final tok = m.group(0)!;
    if (m.group(1) != null) {
      out.add(TextSpan(
        text: tok.substring(1, tok.length - 1),
        style: base.copyWith(
          fontFamily: 'monospace',
          backgroundColor: c.text.withOpacity(0.10),
          color: c.gold,
        ),
      ));
    } else if (m.group(2) != null || m.group(3) != null) {
      out.add(_inlineMath(tok.substring(2, tok.length - 2), base, c));
    } else if (m.group(4) != null) {
      out.add(_inlineMath(tok.substring(1, tok.length - 1), base, c));
    } else if (m.group(5) != null || m.group(6) != null) {
      out.addAll(inlineSpans(tok.substring(2, tok.length - 2),
          base.copyWith(fontWeight: FontWeight.w700), c, depth + 1));
    } else if (m.group(7) != null) {
      out.addAll(inlineSpans(tok.substring(2, tok.length - 2),
          base.copyWith(decoration: TextDecoration.lineThrough), c, depth + 1));
    } else if (m.group(8) != null) {
      final label = tok.substring(1, tok.indexOf(']'));
      out.add(TextSpan(
        text: label,
        style: base.copyWith(
            color: c.teal, decoration: TextDecoration.underline),
      ));
    } else if (m.group(9) != null) {
      out.addAll(inlineSpans(tok.substring(1, tok.length - 1),
          base.copyWith(fontStyle: FontStyle.italic), c, depth + 1));
    } else {
      out.add(_inlineMath(tok, base, c));
    }
    pos = m.end;
  }
  if (pos < s.length) {
    out.add(TextSpan(text: s.substring(pos), style: base));
  }
  return out;
}

class MarkdownView extends StatelessWidget {
  final String data;
  final double fontSize;
  const MarkdownView(this.data, {super.key, this.fontSize = 15});

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    final base = TextStyle(fontSize: fontSize, height: 1.6, color: c.text);
    final blocks = parseMarkdown(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final b in blocks) _buildBlock(b, c, base)],
    );
  }
}

Widget _buildBlock(MdBlock b, NoonColors c, TextStyle base) {
  if (b.kind == MdKind.heading) return _heading(b, c, base);
  if (b.kind == MdKind.bullet) return _bullet(b, c, base);
  if (b.kind == MdKind.numbered) return _numbered(b, c, base);
  if (b.kind == MdKind.quote) return _quote(b, c, base);
  if (b.kind == MdKind.code) return _code(b, c, base);
  if (b.kind == MdKind.math) return _mathBlock(b, c, base);
  if (b.kind == MdKind.rule) {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 10),
      color: c.border,
    );
  }
  if (b.kind == MdKind.table) return _table(b, c, base);
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text.rich(TextSpan(children: inlineSpans(b.text, base, c))),
  );
}

Widget _mathBlock(MdBlock b, NoonColors c, TextStyle base) {
  final fs = (base.fontSize ?? 15) + 4;
  if (b.level == 0) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: _texError(b.text, c, base.copyWith(color: c.muted)),
    );
  }
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: LayoutBuilder(
      builder: (ctx, cons) {
        final minW = cons.maxWidth.isFinite ? cons.maxWidth : 0.0;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: minW),
            child: Center(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Math.tex(
                  b.text,
                  mathStyle: MathStyle.display,
                  textStyle: TextStyle(fontSize: fs, color: c.text),
                  onErrorFallback: (err) => _texError(b.text, c, base),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget _heading(MdBlock b, NoonColors c, TextStyle base) {
  final extra =
      b.level == 1 ? 5.0 : (b.level == 2 ? 3.0 : (b.level == 3 ? 1.5 : 0.0));
  final st = base.copyWith(
    fontSize: (base.fontSize ?? 15) + extra,
    fontWeight: FontWeight.w700,
    color: b.level <= 2 ? c.gold : c.text,
  );
  return Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Text.rich(TextSpan(children: inlineSpans(b.text, st, c))),
  );
}

Widget _bullet(MdBlock b, NoonColors c, TextStyle base) => Padding(
      padding:
          EdgeInsetsDirectional.only(start: 6.0 + 14.0 * b.level, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•',
              style: base.copyWith(color: c.gold, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: inlineSpans(b.text, base, c))),
          ),
        ],
      ),
    );

Widget _numbered(MdBlock b, NoonColors c, TextStyle base) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 6, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text('${b.level}.',
                style:
                    base.copyWith(color: c.gold, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: inlineSpans(b.text, base, c))),
          ),
        ],
      ),
    );

Widget _quote(MdBlock b, NoonColors c, TextStyle base) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsetsDirectional.only(start: 10, top: 4, bottom: 4),
      decoration: BoxDecoration(
        border: BorderDirectional(start: BorderSide(color: c.purple, width: 3)),
      ),
      child: Text.rich(TextSpan(
          children: inlineSpans(b.text, base.copyWith(color: c.muted), c))),
    );

Widget _code(MdBlock b, NoonColors c, TextStyle base) => Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 2, bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.text.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(
            b.text,
            style: base.copyWith(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 15) - 1.5,
              height: 1.4,
            ),
          ),
        ),
      ),
    );

TextAlign _textAlign(String a) {
  if (a == 'center') return TextAlign.center;
  if (a == 'end') return TextAlign.end;
  return TextAlign.start;
}

Widget _table(MdBlock b, NoonColors c, TextStyle base) {
  if (b.rows.isEmpty || b.rows.first.isEmpty) return const SizedBox.shrink();
  final cols = b.rows.first.length;
  final widths = <int, TableColumnWidth>{};
  for (var i = 0; i < cols; i++) {
    var mx = 3;
    for (final r in b.rows) {
      if (i < r.length && r[i].length > mx) mx = r[i].length;
    }
    final w = (mx * 8.5 + 24).clamp(70.0, 210.0);
    widths[i] = FixedColumnWidth(w.toDouble());
  }
  final cell = base.copyWith(fontSize: (base.fontSize ?? 15) - 1);
  final rows = <TableRow>[];
  for (var ri = 0; ri < b.rows.length; ri++) {
    final r = b.rows[ri];
    final head = ri == 0;
    rows.add(TableRow(
      decoration: head
          ? BoxDecoration(color: c.gold.withOpacity(0.18))
          : (ri.isEven ? BoxDecoration(color: c.text.withOpacity(0.04)) : null),
      children: [
        for (var i = 0; i < cols; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Text.rich(
              TextSpan(
                children: inlineSpans(
                  i < r.length ? r[i] : '',
                  head ? cell.copyWith(fontWeight: FontWeight.w700) : cell,
                  c,
                ),
              ),
              textAlign: _textAlign(i < b.aligns.length ? b.aligns[i] : 'start'),
            ),
          ),
      ],
    ));
  }
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 12),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Table(
          columnWidths: widths,
          border: TableBorder.all(color: c.border),
          children: rows,
        ),
      ),
    ),
  );
}
