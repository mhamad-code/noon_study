import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noon_study/alarms.dart';
import 'package:noon_study/data.dart';
import 'package:noon_study/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

Schedule _sched(String start, String end) =>
    Schedule.parse(jsonDecode(jsonEncode({
      'version': 1,
      'week': {
        'sunday': [
          {'subject': 'رياضيات', 'start': start, 'end': end},
        ],
      },
    }))).schedule!;

void main() {
  late tz.TZDateTime now; // Wednesday 2026-10-21 10:00 UTC

  setUpAll(() {
    tzdata.initializeTimeZones();
    now = tz.TZDateTime(tz.UTC, 2026, 10, 21, 10, 0);
  });

  test('no pre-reminder by default', () {
    expect(AlarmService.plan(_sched('07:00', '09:00'), now).length, 2);
  });

  test('pre-reminder adds one alarm before the start', () {
    final plan = AlarmService.plan(_sched('07:00', '09:00'), now,
        settings: AppSettings.defaults.copyWith(preMinutes: 5));
    expect(plan.length, 3);
    final pre = plan.firstWhere((a) => a.kind == 2);
    expect(pre.when.hour, 6);
    expect(pre.when.minute, 55);
    expect(pre.when.day, 25);
    expect(plan.map((a) => a.id).toSet().length, 3);
  });

  test('pre-reminder crossing midnight moves to the previous day', () {
    final plan = AlarmService.plan(_sched('00:03', '01:00'), now,
        settings: AppSettings.defaults.copyWith(preMinutes: 5));
    final pre = plan.firstWhere((a) => a.kind == 2);
    expect(pre.when.day, 24);
    expect(pre.when.hour, 23);
    expect(pre.when.minute, 58);
  });

  test('alarm signature changes with options', () {
    final a = AppSettings.defaults;
    expect(a.signature, a.copyWith().signature);
    expect(a.signature, isNot(a.copyWith(vibrate: false).signature));
    expect(a.signature, isNot(a.copyWith(ringSeconds: 90).signature));
    expect(a.signature, a.copyWith(themeMode: 'light').signature);
  });

  test('invalid stored values fall back to safe defaults', () async {
    SharedPreferences.setMockInitialValues({
      's_theme': 'weird',
      's_ring': 9999,
      's_pre': 7,
      's_start': 'nope',
    });
    final s = await AppSettings.load();
    expect(s.themeMode, 'dark');
    expect(s.ringSeconds, 300);
    expect(s.preMinutes, 0);
    expect(s.startSound, 'alarm');
  });
}
