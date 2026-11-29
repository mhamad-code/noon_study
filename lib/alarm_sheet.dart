import 'package:flutter/material.dart';
import 'alarms.dart';
import 'background.dart';
import 'data.dart';
import 'theme.dart';

class BellButton extends StatelessWidget {
  const BellButton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    return IconBtn(
      icon: Icons.alarm,
      color: c.teal,
      onTap: () => showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => const AlarmSheet(),
      ),
    );
  }
}

class AlarmSheet extends StatefulWidget {
  const AlarmSheet({super.key});
  @override
  State<AlarmSheet> createState() => _AlarmSheetState();
}

class _AlarmSheetState extends State<AlarmSheet> {
  AlarmStatus? _st;
  String _note = '';
  String _bg = '';
  bool _noteOk = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await AlarmService.status();
    final bg = await backgroundInfo();
    if (mounted) {
      setState(() {
        _st = s;
        _bg = bg;
      });
    }
  }

  Future<void> _perms() async {
    await AlarmService.requestPermissions();
    await _load();
  }

  Future<void> _reschedule() async {
    final c = await ScheduleService.loadCached();
    if (c == null) {
      setState(() {
        _noteOk = false;
        _note = 'ما في جدول محفوظ. افتح التطبيق مع إنترنت أول مرة.';
      });
      return;
    }
    final o = await AlarmService.ensureScheduled(c, force: true);
    setState(() {
      if (o.planned == 0) {
        _noteOk = true;
        _note = 'ما في دروس لجدولتها.';
      } else if (o.ok) {
        _noteOk = o.warning == null;
        _note = 'تمت جدولة ${o.scheduled} منبه';
      } else {
        _noteOk = false;
        _note = o.warning ?? 'فشلت الجدولة';
      }
    });
    await _load();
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

  Widget _row(NoonColors c, String t, bool ok) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(ok ? Icons.check_circle : Icons.error_outline,
                color: ok ? c.teal : c.gold, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(t)),
          ],
        ),
      );

  Widget _warn(NoonColors c, String t) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(t, style: TextStyle(fontSize: 12, color: c.gold)),
      );

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    final s = _st;
    final last = AlarmService.last;
    final dataErr = ScheduleService.lastError;
    var pendingText = '';
    var pendingOk = false;
    if (s != null) {
      pendingText = 'منبهات مجدولة: ${s.pending}';
      pendingOk = s.pending > 0;
      if (last != null && last.planned != s.pending) {
        pendingText = 'منبهات مجدولة: ${s.pending} من ${last.planned}';
        pendingOk = false;
      }
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: SafeArea(
        top: false,
        child: Glass(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('المنبهات',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (s == null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                        child: CircularProgressIndicator(color: c.gold)),
                  )
                else ...[
                  _row(c, 'صلاحية الإشعارات', s.notifications),
                  _row(c, 'المنبهات الدقيقة', s.exact),
                  _row(c, pendingText, pendingOk),
                  _row(c, _bg, _bg.startsWith('آخر')),
                ],
                if (last != null && last.warning != null)
                  _warn(c, last.warning!),
                if (dataErr != null) _warn(c, dataErr),
                ActionBtn(
                    text: 'تفعيل الصلاحيات',
                    icon: Icons.lock_open,
                    color: c.gold,
                    onTap: _perms),
                ActionBtn(
                    text: 'إعادة جدولة المنبهات',
                    icon: Icons.sync,
                    color: c.teal,
                    onTap: _reschedule),
                ActionBtn(
                    text: 'تجربة منبه بعد 10 ثواني',
                    icon: Icons.notifications_active,
                    color: c.purple,
                    onTap: _test),
                if (_note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_note,
                        style: TextStyle(color: _noteOk ? c.teal : c.gold)),
                  ),
                const SizedBox(height: 14),
                Text(
                  'مهم: من إعدادات الجوال ← التطبيقات ← NOON ← البطارية، '
                  'اختر "بدون قيود" حتى ما يوقف النظام المنبه.',
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
