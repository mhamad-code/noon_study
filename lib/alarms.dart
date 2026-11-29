import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'data.dart';
import 'settings.dart';

class AlarmStatus {
  final bool notifications, exact;
  final int pending;
  AlarmStatus(this.notifications, this.exact, this.pending);
}

class PlannedAlarm {
  final int id;
  final String title, body;
  final tz.TZDateTime when;
  final int kind; // 0 بداية، 1 نهاية، 2 تنبيه قبل الدرس
  PlannedAlarm(this.id, this.title, this.body, this.when, this.kind);
  bool get start => kind == 0;
}

class ScheduleOutcome {
  final int planned, scheduled;
  final String? warning;
  ScheduleOutcome(this.planned, this.scheduled, this.warning);
  bool get ok => scheduled == planned;
}

class AlarmService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _sigKey = 'alarm_signature';
  static const _testId = 9999;

  static ScheduleOutcome? last;
  static Future<void> _queue = Future<void>.value();

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final name = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      _fallbackLocation();
    }
    try {
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
    } catch (_) {}
  }

  static void _fallbackLocation() {
    final off = DateTime.now().timeZoneOffset.inMilliseconds;
    final ms = DateTime.now().millisecondsSinceEpoch;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.timeZone(ms).offset == off) {
        tz.setLocalLocation(loc);
        return;
      }
    }
  }

  static Future<void> requestPermissions() async {
    try {
      await _android?.requestNotificationsPermission();
      await _android?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  static Future<int> _pendingCount() async {
    final list = await _plugin.pendingNotificationRequests();
    return list.where((r) => r.id != _testId).length;
  }

  static Future<AlarmStatus> status() async {
    try {
      final n = await _android?.areNotificationsEnabled() ?? false;
      final e = await _android?.canScheduleExactNotifications() ?? false;
      return AlarmStatus(n, e, await _pendingCount());
    } catch (_) {
      return AlarmStatus(false, false, 0);
    }
  }

  static NotificationDetails _details(int kind, AppSettings st) {
    if (kind == 2) {
      return NotificationDetails(
        android: AndroidNotificationDetails(
          'noon_pre_v1',
          'تنبيه قبل الدرس',
          channelDescription: 'تنبيه هادئ قبل بداية الدرس',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          autoCancel: true,
        ),
      );
    }
    final start = kind == 0;
    final sound = soundByKey(start ? st.startSound : st.endSound);
    final seconds =
        start ? st.ringSeconds : (st.ringSeconds < 30 ? st.ringSeconds : 30);
    final channelId =
        'noon_${start ? 'start' : 'end'}_${sound.key}_${st.vibrate ? 'v' : 'q'}_v2';
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        start ? 'بداية الدرس' : 'نهاية الدرس',
        channelDescription: 'منبهات جدول الدراسة',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: UriAndroidNotificationSound(sound.uri),
        playSound: true,
        enableVibration: st.vibrate,
        vibrationPattern: st.vibrate
            ? Int64List.fromList([0, 700, 350, 700, 350, 700])
            : null,
        fullScreenIntent: true,
        visibility: NotificationVisibility.public,
        timeoutAfter: seconds * 1000,
        additionalFlags: Int32List.fromList(<int>[4]),
        autoCancel: true,
      ),
    );
  }

  /// أقرب موعد قادم (بعد now) لليوم day (الأحد=0) والوقت hhmm
  static tz.TZDateTime? nextOccurrence(
      int day, String hhmm, tz.TZDateTime now) {
    final mins = timeToMinutes(hhmm);
    if (mins < 0) return null;
    final h = mins ~/ 60;
    final m = mins % 60;
    var d = tz.TZDateTime(now.location, now.year, now.month, now.day, h, m);
    for (int i = 0; i < 8; i++) {
      if (d.weekday % 7 == day && d.isAfter(now)) return d;
      d = tz.TZDateTime(now.location, d.year, d.month, d.day + 1, h, m);
    }
    return null;
  }

  /// بيحسب كل منبهات الأسبوع (بدون ما يجدول شي)
  static List<PlannedAlarm> plan(Schedule s, tz.TZDateTime now,
      {AppSettings? settings}) {
    final pre = settings?.preMinutes ?? 0;
    final out = <PlannedAlarm>[];
    for (int d = 0; d < 7; d++) {
      final lessons = s.week[dayKeys[d]] ?? <Lesson>[];
      for (int i = 0; i < lessons.length && i < 40; i++) {
        final l = lessons[i];
        final range = fmtRange(l);
        final body = l.pages.isEmpty ? range : '${l.pages}  ·  $range';

        final a = nextOccurrence(d, l.start, now);
        if (a != null) {
          out.add(PlannedAlarm(
              d * 100 + i * 2, 'حان وقت ${l.subject} 📖', body, a, 0));
        }
        if (l.end.isNotEmpty) {
          final b = nextOccurrence(d, l.end, now);
          if (b != null) {
            out.add(PlannedAlarm(d * 100 + i * 2 + 1,
                'انتهى وقت ${l.subject} ✅', 'أحسنت! خذ استراحة', b, 1));
          }
        }
        if (pre > 0) {
          final sm = timeToMinutes(l.start);
          if (sm >= 0) {
            var pm = sm - pre;
            var pd = d;
            if (pm < 0) {
              pm += 1440;
              pd = (d + 6) % 7;
            }
            final hh = (pm ~/ 60).toString().padLeft(2, '0');
            final mm = (pm % 60).toString().padLeft(2, '0');
            final c = nextOccurrence(pd, '$hh:$mm', now);
            if (c != null) {
              out.add(PlannedAlarm(5000 + d * 100 + i,
                  'بعد $pre دقائق: ${l.subject}', body, c, 2));
            }
          }
        }
      }
    }
    return out;
  }

  /// بيتأكد إن المنبهات مطابقة للجدول والإعدادات. ما بيعيد الجدولة إلا إذا لزم
  static Future<ScheduleOutcome> ensureScheduled(Schedule s,
      {bool force = false}) {
    final c = Completer<ScheduleOutcome>();
    _queue = _queue.then((_) async {
      try {
        c.complete(await _ensure(s, force));
      } catch (e) {
        final o = ScheduleOutcome(0, 0, 'خطأ بالجدولة: $e');
        last = o;
        c.complete(o);
      }
    });
    return c.future;
  }

  static Future<ScheduleOutcome> _ensure(Schedule s, bool force) async {
    final st = await AppSettings.load();
    final now = tz.TZDateTime.now(tz.local);
    final planned = plan(s, now, settings: st);
    final android = _android;
    final notifOn = await android?.areNotificationsEnabled() ?? true;
    final exact = await android?.canScheduleExactNotifications() ?? false;

    final warns = <String>[];
    if (!notifOn) warns.add('إشعارات التطبيق مغلقة، فعّلها من زر الجرس');
    if (!exact) warns.add('المنبهات الدقيقة غير مفعّلة، ممكن يتأخر المنبه');

    final sig =
        '${s.signature}|exact=$exact|tz=${tz.local.name}|fmt=12h|${st.signature}';
    final prefs = await SharedPreferences.getInstance();
    final pending = await _pendingCount();

    if (!force &&
        prefs.getString(_sigKey) == sig &&
        pending == planned.length) {
      final o = ScheduleOutcome(
          planned.length, pending, warns.isEmpty ? null : warns.join(' · '));
      last = o;
      return o;
    }

    await _plugin.cancelAll();
    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    String? firstErr;
    for (final a in planned) {
      try {
        await _plugin.zonedSchedule(
          a.id,
          a.title,
          a.body,
          a.when,
          _details(a.kind, st),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      } catch (e) {
        firstErr ??= e.toString();
      }
    }

    final scheduled = await _pendingCount();
    if (scheduled == planned.length) {
      await prefs.setString(_sigKey, sig);
    } else {
      await prefs.remove(_sigKey);
      final missing = planned.length - scheduled;
      warns.insert(0,
          'فشلت جدولة $missing منبه${firstErr == null ? '' : ' ($firstErr)'}');
    }
    final o = ScheduleOutcome(
        planned.length, scheduled, warns.isEmpty ? null : warns.join(' · '));
    last = o;
    return o;
  }

  /// بيرجع null إذا نجحت الجدولة، أو نص الخطأ
  static Future<String?> test() async {
    try {
      final st = await AppSettings.load();
      final exact = await _android?.canScheduleExactNotifications() ?? false;
      await _plugin.zonedSchedule(
        _testId,
        'تجربة منبه NOON ⏰',
        'إذا سمعت هالصوت فالمنبه شغّال',
        tz.TZDateTime.now(tz.local).add(const Duration(seconds: 10)),
        _details(0, st),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
      return null;
    } catch (e) {
      return e.toString();
    }
  }
}
