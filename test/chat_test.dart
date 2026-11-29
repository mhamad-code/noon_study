import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noon_study/chat_context.dart';
import 'package:noon_study/chat_store.dart';
import 'package:noon_study/data.dart';
import 'package:shared_preferences/shared_preferences.dart';

Schedule _s() => Schedule.parse(jsonDecode(jsonEncode({
      'version': 1,
      'week': {
        'wednesday': [
          {'subject': 'علوم', 'start': '15:00', 'end': '17:30', 'pages': '10 صفحات'},
          {'subject': 'عربي', 'start': '19:00', 'end': '21:30', 'pages': '10 صفحات'},
        ],
      },
    }))).schedule!;

void main() {
  test('system prompt has current lesson, next lesson and subject', () {
    final p = buildSystemPrompt(_s(), DateTime(2026, 10, 21, 16, 0),
        subject: 'علوم');
    expect(p, contains('الدرس الجاري: علوم'));
    expect(p, contains('الدرس القادم: عربي'));
    expect(p, contains('المادة المختارة: علوم'));
  });

  test('system prompt handles no current lesson and no schedule', () {
    final a = buildSystemPrompt(_s(), DateTime(2026, 10, 21, 12, 0));
    expect(a, contains('لا يوجد درس جاري الآن'));
    final b = buildSystemPrompt(null, DateTime(2026, 10, 21, 12, 0));
    expect(b, contains('غير متوفر'));
  });

  test('chat history round-trips and skips empty replies', () async {
    SharedPreferences.setMockInitialValues({});
    await ChatStore.save([
      ChatMsg('user', 'مرحبا'),
      ChatMsg('assistant', 'أهلاً'),
      ChatMsg('assistant', ''),
    ]);
    final l = await ChatStore.load();
    expect(l.length, 2);
    expect(l[1].content, 'أهلاً');
    await ChatStore.clear();
    expect(await ChatStore.load(), isEmpty);
  });
}
