import 'data.dart';

/// تعليمات المساعد + معلومات الجدول والوقت الحالي
String buildSystemPrompt(Schedule? s, DateTime now, {String? subject}) {
  final b = StringBuffer();
  b.writeln('أنت "مساعد NOON"، مساعد دراسة لطالب. جاوب بالعربية البسيطة وباختصار.');
  b.writeln('قواعد الرد:');
  b.writeln('- استخدم Markdown: عناوين قصيرة، قوائم، **خط عريض** للمهم، وجداول (| عمود | عمود |) لما تكون الخطة أو المقارنة أو النتائج أوضح بجدول.');
  b.writeln(r'- المعادلات والرموز الرياضية: اكتبها دائماً بصيغة LaTeX. داخل السطر بين $ و $ مثل $x^{2}$، والمعادلة المستقلة بين $$ و $$ وبسطر لوحدها.');
  b.writeln(r'- ممنوع تكتب الأس أو الجذر أو الكسر كنص عادي (مثل x^2 أو sqrt(x) أو a/b). استخدم x^{2} و \sqrt{x} و \frac{a}{b} و \cdot و \times و \le و \ge و \pm.');
  b.writeln(r'- حل المسائل خطوة خطوة، وكل خطوة بمعادلة مستقلة بين $$ و $$. اكتب الكلمات العربية خارج LaTeX، وحط الرموز والأرقام فقط داخله.');
  b.writeln(r'- الصيغ الكيميائية: $\mathrm{H_2O}$ و $\mathrm{CO_2}$.');
  b.writeln('- بالرياضيات والفيزياء والكيمياء: اشرح الفكرة وراجع الحساب قبل النتيجة.');
  b.writeln('- بالإنكليزي والفرنسي: صحح الأخطاء واشرح السبب بمثال قصير.');
  b.writeln('- إذا مش متأكد قول هيك بصراحة، ولا تخترع معلومات أو أرقام صفحات.');
  b.writeln('- ما بتقدر تعدّل جدول الطالب أو المنبهات. إذا طلب هيك وجّهه يعدّل ملف update.json.');
  b.writeln('- بوضع الاختبار: اسأل سؤال واحد بس كل مرة، انتظر جواب الطالب، صححه، وبعد 5 أسئلة اعرض النتيجة بجدول.');

  final today = now.weekday % 7;
  final hh = now.hour.toString().padLeft(2, '0');
  final mm = now.minute.toString().padLeft(2, '0');
  final nowMin = now.hour * 60 + now.minute;
  b.writeln('الوقت الآن: ${dayNames[today]} ${fmt12('$hh:$mm')}');

  if (s == null) {
    b.writeln('جدول الطالب غير متوفر حالياً.');
  } else {
    final lessons = s.week[dayKeys[today]] ?? <Lesson>[];
    if (lessons.isEmpty) {
      b.writeln('دروس اليوم: لا يوجد.');
    } else {
      b.writeln('دروس اليوم:');
      for (final l in lessons) {
        final pg = l.pages.isEmpty ? '' : ' (${l.pages})';
        b.writeln('- ${l.subject}: ${fmtRange(l)}$pg');
      }
    }
    Lesson? cur;
    Lesson? next;
    for (final l in lessons) {
      final sm = timeToMinutes(l.start);
      final em = l.end.isEmpty ? -1 : timeToMinutes(l.end);
      if (cur == null && em > sm && nowMin >= sm && nowMin < em) cur = l;
      if (next == null && sm > nowMin) next = l;
    }
    b.writeln(cur == null
        ? 'لا يوجد درس جاري الآن.'
        : 'الدرس الجاري: ${cur.subject} (${fmtRange(cur)})');
    b.writeln(next == null
        ? 'لا يوجد درس قادم اليوم.'
        : 'الدرس القادم: ${next.subject} (${fmtRange(next)})');

    b.writeln('جدول الأسبوع (المواد فقط):');
    for (var d = 0; d < 7; d++) {
      final names = (s.week[dayKeys[d]] ?? <Lesson>[]).map((l) => l.subject);
      if (names.isNotEmpty) b.writeln('- ${dayNames[d]}: ${names.join('، ')}');
    }
  }
  if (subject != null && subject.isNotEmpty) {
    b.writeln('المادة المختارة: $subject');
  }
  return b.toString();
}
