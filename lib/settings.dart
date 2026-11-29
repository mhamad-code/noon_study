import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoundChoice {
  final String key, label, uri;
  const SoundChoice(this.key, this.label, this.uri);
}

const soundChoices = <SoundChoice>[
  SoundChoice('alarm', 'منبه الجهاز', 'content://settings/system/alarm_alert'),
  SoundChoice('ringtone', 'نغمة الاتصال', 'content://settings/system/ringtone'),
  SoundChoice('notification', 'نغمة الإشعارات',
      'content://settings/system/notification_sound'),
];

SoundChoice soundByKey(String key) => soundChoices
    .firstWhere((s) => s.key == key, orElse: () => soundChoices.first);

class AppSettings {
  final String themeMode; // system | light | dark
  final String startSound;
  final String endSound;
  final int ringSeconds;
  final bool vibrate;
  final int preMinutes; // 0 = بدون

  const AppSettings({
    required this.themeMode,
    required this.startSound,
    required this.endSound,
    required this.ringSeconds,
    required this.vibrate,
    required this.preMinutes,
  });

  static const defaults = AppSettings(
    themeMode: 'dark',
    startSound: 'alarm',
    endSound: 'notification',
    ringSeconds: 60,
    vibrate: true,
    preMinutes: 0,
  );

  /// بصمة إعدادات المنبه فقط (المظهر ما بيأثر عليها)
  String get signature =>
      '$startSound|$endSound|$ringSeconds|$vibrate|$preMinutes';

  AppSettings copyWith({
    String? themeMode,
    String? startSound,
    String? endSound,
    int? ringSeconds,
    bool? vibrate,
    int? preMinutes,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        startSound: startSound ?? this.startSound,
        endSound: endSound ?? this.endSound,
        ringSeconds: ringSeconds ?? this.ringSeconds,
        vibrate: vibrate ?? this.vibrate,
        preMinutes: preMinutes ?? this.preMinutes,
      );

  static String _pick(String? v, List<String> ok, String fallback) =>
      (v != null && ok.contains(v)) ? v : fallback;

  static Future<AppSettings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final keys = soundChoices.map((s) => s.key).toList();
      final ring =
          (p.getInt('s_ring') ?? defaults.ringSeconds).clamp(15, 300).toInt();
      final pre = p.getInt('s_pre') ?? 0;
      return AppSettings(
        themeMode: _pick(p.getString('s_theme'),
            const ['system', 'light', 'dark'], defaults.themeMode),
        startSound: _pick(p.getString('s_start'), keys, defaults.startSound),
        endSound: _pick(p.getString('s_end'), keys, defaults.endSound),
        ringSeconds: ring,
        vibrate: p.getBool('s_vib') ?? true,
        preMinutes: const [0, 3, 5, 10, 15].contains(pre) ? pre : 0,
      );
    } catch (_) {
      return defaults;
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('s_theme', themeMode);
      await p.setString('s_start', startSound);
      await p.setString('s_end', endSound);
      await p.setInt('s_ring', ringSeconds);
      await p.setBool('s_vib', vibrate);
      await p.setInt('s_pre', preMinutes);
    } catch (_) {}
  }
}

final ValueNotifier<AppSettings> appSettings =
    ValueNotifier<AppSettings>(AppSettings.defaults);
