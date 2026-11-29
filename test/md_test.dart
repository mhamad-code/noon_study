import 'package:flutter/material.dart';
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
}
