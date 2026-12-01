import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart' show Math;
import 'package:flutter_test/flutter_test.dart';
import 'package:noon_study/md.dart';
import 'package:noon_study/theme.dart';

void main() {
  test('parses headings, paragraphs and lists', () {
    final b = parseMarkdown(
        '# عنوان\n\nنص عادي\nسطر ثاني\n\n- نقطة 1\n- نقطة 2\n\n1. أول\n2. ثاني');
    expect(b.map((e) => e.kind).toList(), [
      MdKind.heading,
      MdKind.paragraph,
      MdKind.bullet,
      MdKind.bullet,
      MdKind.numbered,
      MdKind.numbered,
    ]);
    expect(b[0].level, 1);
    expect(b[1].text, 'نص عادي\nسطر ثاني');
    expect(b[5].level, 2);
  });

  test('parses tables with alignment', () {
    final b = parseMarkdown(
        '| الفترة | الصفحات |\n|---|:---:|\n| 4:00 | 1-5 |\n| 4:30 | 6-10 |');
    expect(b.length, 1);
    expect(b[0].kind, MdKind.table);
    expect(b[0].rows.length, 3);
    expect(b[0].rows[0], ['الفترة', 'الصفحات']);
    expect(b[0].rows[2], ['4:30', '6-10']);
    expect(b[0].aligns, ['start', 'center']);
  });

  test('handles unterminated code fence while streaming', () {
    final b = parseMarkdown('```dart\nvoid main() {}');
    expect(b.single.kind, MdKind.code);
    expect(b.single.lang, 'dart');
    expect(b.single.text, 'void main() {}');
  });

  test('inline formatting keeps the plain text', () {
    final spans = inlineSpans('عادي **عريض** و `كود` و ~~مشطوب~~',
        const TextStyle(), const NoonColors(true));
    expect(TextSpan(children: spans).toPlainText(), 'عادي عريض و كود و مشطوب');
  });

  test('multi-line math block is parsed', () {
    final b = parseMarkdown('قبل\n\n\$\$\nx^2 + 1\n\$\$\n\nبعد');
    expect(b.map((e) => e.kind).toList(),
        [MdKind.paragraph, MdKind.math, MdKind.paragraph]);
    expect(b[1].text, 'x^2 + 1');
    expect(b[1].level, 1);
  });

  test('single-line math blocks with dollars and brackets', () {
    final a = parseMarkdown(r'$$\frac{a}{b}$$');
    expect(a.single.kind, MdKind.math);
    expect(a.single.text, r'\frac{a}{b}');
    final b = parseMarkdown(r'\[ a+b \]');
    expect(b.single.kind, MdKind.math);
    expect(b.single.text, 'a+b');
  });

  test('unterminated math block is marked incomplete', () {
    final b = parseMarkdown('\$\$\nx^2');
    expect(b.single.kind, MdKind.math);
    expect(b.single.level, 0);
  });

  test('inline math becomes widgets, currency does not', () {
    const st = TextStyle(fontSize: 15);
    const c = NoonColors(true);
    final a = inlineSpans(r'قيمة $x^{2}$ و \(y\)', st, c);
    expect(a.whereType<WidgetSpan>().length, 2);
    final b = inlineSpans(r'سعره $5 و $10', st, c);
    expect(b.whereType<WidgetSpan>(), isEmpty);
  });

  test('bare superscripts are rendered as math', () {
    final a = inlineSpans('المعادلة x^2 + 1',
        const TextStyle(fontSize: 15), const NoonColors(true));
    expect(a.whereType<WidgetSpan>().length, 1);
  });

  testWidgets('MarkdownView renders a table without errors', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(true),
      home: const Scaffold(
        body: SingleChildScrollView(
          child: MarkdownView(
              '## خطة\n\n| الفترة | الصفحات |\n|---|---|\n| 4:00 | 1-5 |\n\n- نقطة'),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byType(Table), findsOneWidget);
  });

  testWidgets('MarkdownView renders a display equation', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(true),
      home: const Scaffold(
        body: SingleChildScrollView(
          child: MarkdownView('الحل:\n\n\$\$x = \\frac{-b}{2a}\$\$\n\nانتهى'),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byType(Math), findsOneWidget);
  });
}
