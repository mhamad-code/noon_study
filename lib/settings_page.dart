import 'package:flutter/material.dart';
import 'alarms.dart';
import 'background.dart';
import 'data.dart';
import 'settings.dart';
import 'theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _info = '';
  String _note = '';
  bool _noteOk = true;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final i = await backgroundInfo();
    if (mounted) setState(() => _info = i);
  }

  Future<void> _apply(AppSettings s, {bool alarms = true}) async {
    appSettings.value = s;
    await s.save();
    if (!alarms) return;
    final cached = await ScheduleService.loadCached();
    if (cached != null) await AlarmService.ensureScheduled(cached);
  }

  Future<void> _test() async {
    final err = await AlarmService.test();
    setState(() {
      _noteOk = err == null;
      _note = err == null
          ? 'رح يرن بعد 10 ثواني. اقفل الشاشة وجرب.'
          : 'فشلت التجربة: $err';
    });
  }

  Future<void> _perms() async {
    await AlarmService.requestPermissions();
  }

  Future<void> _check() async {
    setState(() {
      _noteOk = true;
      _note = 'جاري الفحص…';
    });
    final s = await ScheduleService.fetchRemote();
    if (!mounted) return;
    setState(() {
      if (s != null) {
        _noteOk = true;
        _note = 'الجدول محدّث (نسخة v${s.version})';
      } else {
        _noteOk = false;
        _note = ScheduleService.lastError ?? 'تعذر الفحص. تأكد من الإنترنت';
      }
    });
    _loadInfo();
  }

  Widget _section(String title, List<Widget> kids) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Glass(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style:
                      const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              ...kids,
            ],
          ),
        ),
      );

  Widget _choice<T>(NoonColors c, T value, List<(T, String)> items,
      void Function(T) onPick) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final it in items)
          GestureDetector(
            onTap: () => onPick(it.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                gradient: it.$1 == value
                    ? LinearGradient(colors: [c.gold, c.purple])
                    : null,
                color: it.$1 == value ? null : c.fill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: it.$1 == value ? Colors.transparent : c.border),
              ),
              child: Text(
                it.$2,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: it.$1 == value ? c.onAccent : c.text,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    return ValueListenableBuilder<AppSettings>(
      valueListenable: appSettings,
      builder: (context, s, _) => Scaffold(
        body: NoonBackground(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Row(
                  children: [
                    IconBtn(
                      icon: Icons.arrow_back,
                      color: c.gold,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 14),
                    const Text('الإعدادات',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 16),
                _section('المظهر', [
                  _choice<String>(
                    c,
                    s.themeMode,
                    const [
                      ('system', 'تلقائي'),
                      ('light', 'فاتح'),
                      ('dark', 'داكن'),
                    ],
                    (v) => _apply(s.copyWith(themeMode: v), alarms: false),
                  ),
                ]),
                _section('صوت بداية الدرس', [
                  _choice<String>(
                    c,
                    s.startSound,
                    [for (final k in soundChoices) (k.key, k.label)],
                    (v) => _apply(s.copyWith(startSound: v)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'بتستخدم نغمات جهازك الحالية. لتغيير النغمة نفسها: '
                    'إعدادات الجوال ← الصوت.',
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ]),
                _section('صوت نهاية الدرس', [
                  _choice<String>(
                    c,
                    s.endSound,
                    [for (final k in soundChoices) (k.key, k.label)],
                    (v) => _apply(s.copyWith(endSound: v)),
                  ),
                ]),
                _section('مدة رنين بداية الدرس', [
                  _choice<int>(
                    c,
                    s.ringSeconds,
                    const [
                      (30, '30 ثانية'),
                      (60, 'دقيقة'),
                      (90, '90 ثانية'),
                      (120, 'دقيقتين'),
                    ],
                    (v) => _apply(s.copyWith(ringSeconds: v)),
                  ),
                ]),
                _section('الاهتزاز', [
                  _choice<bool>(
                    c,
                    s.vibrate,
                    const [(true, 'مفعّل'), (false, 'متوقف')],
                    (v) => _apply(s.copyWith(vibrate: v)),
                  ),
                ]),
                _section('تنبيه قبل الدرس', [
                  _choice<int>(
                    c,
                    s.preMinutes,
                    const [
                      (0, 'بدون'),
                      (3, '3 دقائق'),
                      (5, '5 دقائق'),
                      (10, '10 دقائق'),
                    ],
                    (v) => _apply(s.copyWith(preMinutes: v)),
                  ),
                ]),
                _section('أدوات', [
                  ActionBtn(
                      text: 'تجربة منبه بعد 10 ثواني',
                      icon: Icons.notifications_active,
                      color: c.purple,
                      onTap: _test),
                  ActionBtn(
                      text: 'تفعيل الصلاحيات',
                      icon: Icons.lock_open,
                      color: c.gold,
                      onTap: _perms),
                  ActionBtn(
                      text: 'افحص التحديث الآن',
                      icon: Icons.refresh,
                      color: c.teal,
                      onTap: _check),
                  if (_note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_note,
                          style: TextStyle(color: _noteOk ? c.teal : c.gold)),
                    ),
                  if (_info.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_info,
                          style: TextStyle(fontSize: 12, color: c.muted)),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
