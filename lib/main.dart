import 'package:flutter/material.dart';
import 'alarm_sheet.dart';
import 'chat_page.dart';
import 'alarms.dart';
import 'background.dart';
import 'data.dart';
import 'settings.dart';
import 'settings_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  appSettings.value = await AppSettings.load();
  await AlarmService.init();
  await setupBackground();
  runApp(const NoonApp());
}

class NoonApp extends StatelessWidget {
  const NoonApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppSettings>(
        valueListenable: appSettings,
        builder: (context, s, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'NOON',
          theme: buildTheme(false),
          darkTheme: buildTheme(true),
          themeMode: s.themeMode == 'light'
              ? ThemeMode.light
              : (s.themeMode == 'system' ? ThemeMode.system : ThemeMode.dark),
          builder: (c, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const HomePage(),
        ),
      );
}

int _min(String t) {
  final m = timeToMinutes(t);
  return m < 0 ? 0 : m;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  Schedule? _schedule;
  bool _loading = false;
  bool _failed = false;
  DateTime _lastDone = DateTime.fromMillisecondsSinceEpoch(0);
  int _day = DateTime.now().weekday % 7;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_loading &&
        DateTime.now().difference(_lastDone) > const Duration(seconds: 60)) {
      _refresh();
    }
  }

  Future<void> _init() async {
    final cached = await ScheduleService.loadCached();
    if (mounted && cached != null) setState(() => _schedule = cached);
    await _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    final fresh = await ScheduleService.fetchRemote();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _lastDone = DateTime.now();
      _failed = fresh == null;
      if (fresh != null) _schedule = fresh;
    });
  }

  void _openChat() {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChatPage(schedule: _schedule)));
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  String _status() {
    if (_loading) return 'جاري التحديث…';
    if (_schedule == null) return _failed ? 'تعذر تحميل الجدول' : '';
    if (_failed) {
      return ScheduleService.lastError ??
          'بدون إنترنت · النسخة المحفوظة v${_schedule!.version}';
    }
    return 'محدّث · النسخة v${_schedule!.version}';
  }

  Widget _header(NoonColors c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShaderMask(
                    shaderCallback: (r) => LinearGradient(
                      colors: [c.gold, c.purple, c.teal],
                    ).createShader(r),
                    child: const Text(
                      'NOON',
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 4,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Text(_status(),
                      style: TextStyle(fontSize: 12, color: c.muted)),
                ],
              ),
            ),
            IconBtn(
                icon: Icons.settings, color: c.purple, onTap: _openSettings),
            const SizedBox(width: 8),
            IconBtn(
                icon: Icons.auto_awesome, color: c.teal, onTap: _openChat),
            const SizedBox(width: 8),
            const BellButton(),
            const SizedBox(width: 8),
            IconBtn(
                icon: Icons.refresh,
                color: c.gold,
                busy: _loading,
                onTap: _refresh),
          ],
        ),
      );

  Widget _dayChips(NoonColors c) {
    final today = DateTime.now().weekday % 7;
    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: 7,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final sel = i == _day;
          return GestureDetector(
            onTap: () => setState(() => _day = i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient:
                    sel ? LinearGradient(colors: [c.gold, c.purple]) : null,
                color: sel ? null : c.fill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: sel
                      ? Colors.transparent
                      : (i == today ? c.teal : c.border),
                ),
                boxShadow: sel
                    ? [
                        BoxShadow(
                            color: c.gold.withOpacity(0.4), blurRadius: 14)
                      ]
                    : null,
              ),
              child: Text(
                dayNames[i],
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: sel ? c.onAccent : c.text,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _msg(NoonColors c, String t) => Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Glass(
          padding: const EdgeInsets.all(24),
          child: Text(
            t,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted),
          ),
        ),
      );

  List<Widget> _items(NoonColors c) {
    if (_schedule == null) {
      return [
        _msg(
            c,
            _loading
                ? 'جاري تحميل الجدول…'
                : 'ما قدرت أحمّل الجدول. تأكد من الإنترنت واسحب للتحديث.')
      ];
    }
    final lessons = _schedule!.week[dayKeys[_day]] ?? <Lesson>[];
    if (lessons.isEmpty) return [_msg(c, 'ما في دروس ${dayNames[_day]} 🌤️')];

    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final isToday = _day == now.weekday % 7;

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: Text(
          '${dayNames[_day]} · ${lessons.length} دروس',
          style: TextStyle(color: c.muted),
        ),
      ),
      for (int i = 0; i < lessons.length; i++)
        LessonCard(
          key: ValueKey('$_day-$i-${lessons[i].subject}'),
          lesson: lessons[i],
          index: i,
          live: isToday &&
              nowMin >= _min(lessons[i].start) &&
              nowMin < _min(lessons[i].end),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    return Scaffold(
      body: NoonBackground(
        child: SafeArea(
          child: Column(
            children: [
              _header(c),
              _dayChips(c),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  color: c.gold,
                  backgroundColor: c.bg2,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: _items(c),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LessonCard extends StatelessWidget {
  final Lesson lesson;
  final int index;
  final bool live;
  const LessonCard({
    super.key,
    required this.lesson,
    required this.index,
    required this.live,
  });

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    final color = [c.gold, c.purple, c.teal][index % 3];
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 350 + index * 90),
      curve: Curves.easeOutCubic,
      builder: (ctx, v, child) => Opacity(
        opacity: v,
        child:
            Transform.translate(offset: Offset(0, 24 * (1 - v)), child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Glass(
          child: IntrinsicHeight(
            child: Row(
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(color: color.withOpacity(0.6), blurRadius: 10)
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              lesson.subject,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (live)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: c.teal.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: c.teal),
                              ),
                              child: Text(
                                'الآن',
                                style: TextStyle(fontSize: 12, color: c.teal),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.schedule, size: 16, color: color),
                          const SizedBox(width: 6),
                          Text(fmtRange(lesson)),
                        ],
                      ),
                      if (lesson.pages.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.menu_book, size: 15, color: color),
                              const SizedBox(width: 6),
                              Text(lesson.pages,
                                  style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
