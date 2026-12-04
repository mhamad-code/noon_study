import 'package:flutter_test/flutter_test.dart';
import 'package:noon_study/books.dart';

/// كتاب تجريبي بـ 200 صفحة (حشو + كلمات محددة بصفحات معروفة)
BookIndex _book() {
  final custom = <int, String>{
    4: 'الغازات: قانون بويل ينص على أن حجم الغاز يتناسب عكساً مع ضغطه عند ثبات درجة الحرارة.',
    5: 'قانون شارل: حجم الغاز يتناسب طرداً مع درجة الحرارة المطلقة عند ثبات الضغط.',
    6: 'قانون الغاز المثالي والمعادلة العامة للغازات.',
    70: 'سرعة التفاعل الكيميائي هي تغير التركيز في وحدة الزمن. قانون السرعة للتفاعل.',
    71: 'العوامل المؤثرة في سرعة التفاعل: التركيز ودرجة الحرارة والمحفز.',
  };
  final pages = <Map<String, dynamic>>[];
  for (var i = 1; i <= 200; i++) {
    final filler = [for (var j = 0; j < 40; j++) 'wd${(i * 7 + j) % 300}'].join(' ');
    pages.add({
      'n': i,
      't': '${custom[i] ?? ''} $filler',
      if (i == 4) 'f': ['P1V1 = P2V2'],
    });
  }
  return BookIndex.fromJson({
    'subject': 'كيمياء',
    'slug': 'chemistry',
    'sha': 'abcdef1234567890',
    'pages_total': 200,
    'units': [
      {'title': 'الكيمياء النووية', 'from': 1, 'to': 3},
      {'title': 'الغازات', 'from': 4, 'to': 69},
      {'title': 'سرعة التفاعل الكيميائي', 'from': 70, 'to': 140},
      {'title': 'الكيمياء التحليلية - الحموض والأسس', 'from': 141, 'to': 170},
      {'title': 'الكيمياء التحليلية - المعايرة الحجمية', 'from': 171, 'to': 200},
    ],
    'pages': pages,
    'bad': 'ignored',
  });
}

void main() {
  test('normalizeAr unifies letters, digits and strips diacritics', () {
    expect(normalizeAr('الأسر الإلكتروني'), 'الاسر الالكتروني');
    expect(normalizeAr('صفحة ٣٥'), 'صفحه 35');
    expect(normalizeAr('مُحَمَّد'), 'محمد');
  });

  test('stemAr removes common prefixes', () {
    expect(stemAr('والغاز'), 'غاز');
    expect(stemAr('الغاز'), 'غاز');
  });

  test('fromJson tolerates bad entries', () {
    final b = BookIndex.fromJson({
      'units': [1, 'x', {'title': 'a'}, {'title': 'ب', 'from': 1, 'to': 2}],
      'pages': [null, {'n': 'x'}, {'n': 1, 't': 'نص'}],
    });
    expect(b.units.length, 1);
    expect(b.pages.length, 1);
  });

  test('search finds the right page for an in-book question', () {
    final r = _book().search('ما هو قانون بويل');
    expect(r.found, isTrue);
    expect(r.hits.first.page.n, 4);
  });

  test('search finds the right unit pages for a topic', () {
    final r = _book().search('عوامل سرعة التفاعل والمحفز');
    expect(r.found, isTrue);
    expect(r.hits.first.page.n, 71);
  });

  test('off-topic questions are not found', () {
    final b = _book();
    expect(b.search('من هو نيوتن').found, isFalse);
    expect(b.search('ما عاصمة فرنسا').found, isFalse);
    expect(b.retrieve('كيف أطبخ الرز').isEmpty, isTrue);
  });

  test('page references are used directly', () {
    final b = _book();
    expect(b.pageRefs('اشرح ص 4'), [4]);
    expect(b.pageRefs('حل التمرين صفحة ٥-٦'), [5, 6]);
    expect(b.pageRefs('ما هو التفاعل'), isEmpty);
    expect(b.pageRefs('اشرح ص 999'), isEmpty);
    expect(b.retrieve('اشرح ص 5').first.page.n, 5);
  });

  test('intent: list of lessons is answered locally', () {
    final b = _book();
    expect(b.detectIntent('كم درس بالكتاب').kind, IntentKind.list);
    expect(b.detectIntent('اعرض الدروس').kind, IntentKind.list);
    expect(b.detectIntent('ما هي دروس الكتاب؟').kind, IntentKind.list);
    expect(b.detectIntent('فهرس الكتاب').kind, IntentKind.list);
  });

  test('intent: summary of a unit by number or by title', () {
    final b = _book();
    final a = b.detectIntent('لخص الدرس 3');
    expect(a.kind, IntentKind.summary);
    expect(a.label, 'سرعة التفاعل الكيميائي');
    expect(a.pages.length, 71);
    final c = b.detectIntent('لخصلي الدرس الثاني');
    expect(c.label, 'الغازات');
    final d = b.detectIntent('لخص لي سرعة التفاعل الكيميائي');
    expect(d.label, 'سرعة التفاعل الكيميائي');
  });

  test('intent: ambiguous or missing unit asks the user to pick', () {
    final b = _book();
    expect(b.detectIntent('لخص').kind, IntentKind.summary);
    expect(b.detectIntent('لخص').pages.isEmpty, isTrue);
    final amb = b.detectIntent('لخصلي الكيمياء التحليلية');
    expect(amb.kind, IntentKind.summary);
    expect(amb.pages.isEmpty, isTrue);
  });

  test('intent: summarizing a topic goes through search, pages through refs', () {
    final b = _book();
    expect(b.detectIntent('لخص لي قانون بويل').kind, IntentKind.qa);
    final r = b.detectIntent('لخص ص 5-6');
    expect(r.kind, IntentKind.summary);
    expect(r.pages.length, 2);
  });

  test('normal questions stay questions', () {
    expect(_book().detectIntent('ما هو قانون بويل').kind, IntentKind.qa);
  });

  test('chunkPages splits long units into bounded chunks', () {
    final b = _book();
    final chunks = chunkPages(b.pagesOfUnit(b.units[2]));
    expect(chunks.length > 1, isTrue);
    final total = chunks.fold<int>(0, (a, c) => a + c.length);
    expect(total, 71);
  });

  test('prompts keep the model inside the book', () {
    final b = _book();
    final p = buildBookSystemPrompt(b, [b.pageByNumber(4)!]);
    expect(p, contains('كتاب "كيمياء" فقط'));
    expect(p, contains('ما لقيت هالشي بالكتاب'));
    expect(p, contains('[صفحة 4 — الدرس: الغازات]'));
    expect(p, contains('P1V1 = P2V2'));
  });

  test('units table and sources line', () {
    final b = _book();
    final t = b.unitsTable();
    expect(t, contains('5 دروس'));
    expect(t, contains('| 3 | سرعة التفاعل الكيميائي | 70–140 | 71 |'));
    expect(sourcesLine([6, 4, 4, 5]), '📖 *المصدر: ص 4، 5، 6*');
  });
}
