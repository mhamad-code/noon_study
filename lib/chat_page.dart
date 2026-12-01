import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'chat_api.dart';
import 'chat_context.dart';
import 'chat_store.dart';
import 'data.dart';
import 'md.dart';
import 'theme.dart';
import 'widgets.dart';

class ChatPage extends StatefulWidget {
  final Schedule? schedule;
  const ChatPage({super.key, this.schedule});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final List<ChatMsg> _msgs = [];
  final TextEditingController _ctl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _focus = FocusNode();
  ChatCanceller? _cx;
  bool _busy = false;
  bool _loaded = false;
  bool _inputHover = false;
  String? _error;
  String? _subject;
  String _hint = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    _init();
  }

  @override
  void dispose() {
    _cx?.cancel();
    _focus.removeListener(_onFocus);
    _ctl.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    final saved = await ChatStore.load();
    if (!mounted) return;
    setState(() {
      _msgs.addAll(saved);
      _loaded = true;
      _subject = _currentSubject();
    });
    _scrollDown(jump: true);
  }

  // ---------- بيانات الجدول ----------
  String? _currentSubject() {
    final s = widget.schedule;
    if (s == null) return null;
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    for (final l in s.week[dayKeys[now.weekday % 7]] ?? <Lesson>[]) {
      final sm = timeToMinutes(l.start);
      final em = l.end.isEmpty ? -1 : timeToMinutes(l.end);
      if (em > sm && nowMin >= sm && nowMin < em) return l.subject;
    }
    return null;
  }

  List<String> _subjects() {
    final s = widget.schedule;
    if (s == null) return const <String>[];
    final seen = <String>[];
    final start = DateTime.now().weekday % 7;
    for (var k = 0; k < 7; k++) {
      final d = (start + k) % 7;
      for (final l in s.week[dayKeys[d]] ?? <Lesson>[]) {
        if (!seen.contains(l.subject)) seen.add(l.subject);
      }
    }
    return seen;
  }

  Lesson? _lessonFor(String subject) {
    final s = widget.schedule;
    if (s == null) return null;
    final today = DateTime.now().weekday % 7;
    for (final l in s.week[dayKeys[today]] ?? <Lesson>[]) {
      if (l.subject == subject) return l;
    }
    for (final k in dayKeys) {
      for (final l in s.week[k] ?? <Lesson>[]) {
        if (l.subject == subject) return l;
      }
    }
    return null;
  }

  // ---------- الأزرار السريعة ----------
  void _quick(String kind) {
    if (_busy) return;
    setState(() => _hint = '');
    if (kind == 'today') {
      _send('اعرض لي دروس اليوم بجدول منظم (المادة، الوقت، الصفحات)، وحدد الدرس الجاري والدرس التالي.');
      return;
    }
    if (kind == 'quiz' || kind == 'plan') {
      final sub = _subject;
      if (sub == null) {
        setState(() => _hint = 'اختار المادة من الأعلى أول');
        return;
      }
      if (kind == 'quiz') {
        _send('اختبرني في مادة $sub. اسألني سؤال واحد بس وانتظر جوابي، ثم صحّحه واشرح الصح باختصار وأعطني السؤال التالي. بعد 5 أسئلة اعرض نتيجتي بجدول (السؤال، جوابي، صح/خطأ، الدرجة).');
        return;
      }
      final l = _lessonFor(sub);
      final pages = (l == null || l.pages.isEmpty) ? '10 صفحات' : l.pages;
      final when = (l == null)
          ? ''
          : (l.end.isEmpty
              ? ' الساعة ${fmt12(l.start)}'
              : ' من ${fmt12(l.start)} إلى ${fmt12(l.end)}');
      _send('عندي حصة $sub$when وعليّ أدرس $pages. قسّم لي الوقت بجدول: الفترة، الصفحات، المدة، النشاط (دراسة / مراجعة / استراحة قصيرة).');
      return;
    }
    final prefix = kind == 'explain'
        ? 'اشرحلي'
        : (kind == 'summary' ? 'لخّص لي' : 'حلّ لي مسألة');
    final sub = _subject;
    _ctl.text = sub == null ? '$prefix: ' : '$prefix في $sub: ';
    _ctl.selection = TextSelection.collapsed(offset: _ctl.text.length);
    _focus.requestFocus();
    setState(() {});
  }

  // ---------- الإرسال ----------
  Future<void> _send(String text) async {
    final t = text.trim();
    if (t.isEmpty || _busy) return;
    _ctl.clear();
    final cx = ChatCanceller();
    setState(() {
      _error = null;
      _hint = '';
      _busy = true;
      _cx = cx;
      _msgs.add(ChatMsg('user', t));
      _msgs.add(ChatMsg('assistant', ''));
    });
    _scrollDown(jump: true);

    final history = _msgs.sublist(0, _msgs.length - 1);
    final window =
        history.length > 10 ? history.sublist(history.length - 10) : history;
    final payload = <Map<String, String>>[
      {
        'role': 'system',
        'content': buildSystemPrompt(widget.schedule, DateTime.now(),
            subject: _subject),
      },
      for (final m in window) m.toJson(),
    ];
    final reply = _msgs.last;

    try {
      await for (final chunk in chatStream(payload, cx)) {
        if (!mounted) return;
        setState(() => reply.content += chunk);
        _scrollDown();
      }
    } on ChatException catch (e) {
      if (mounted && !cx.cancelled) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !cx.cancelled) {
        setState(() => _error = 'صار خطأ غير متوقع، جرّب مرة ثانية');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (reply.content.trim().isEmpty) _msgs.remove(reply);
        });
      }
      unawaited(ChatStore.save(_msgs));
    }
  }

  void _retry() {
    if (_busy) return;
    final idx = _msgs.lastIndexWhere((m) => m.role == 'user');
    if (idx < 0) return;
    final text = _msgs[idx].content;
    setState(() {
      _msgs.removeRange(idx, _msgs.length);
      _error = null;
    });
    _send(text);
  }

  Future<void> _newChat() async {
    _cx?.cancel();
    await ChatStore.clear();
    if (!mounted) return;
    setState(() {
      _msgs.clear();
      _error = null;
      _busy = false;
    });
  }

  void _scrollDown({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (jump || max - _scroll.offset < 260) _scroll.jumpTo(max);
    });
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _hint = 'تم النسخ ✓');
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _hint == 'تم النسخ ✓') setState(() => _hint = '');
    });
  }

  // ---------- الواجهة ----------
  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    return Scaffold(
      body: NoonBackground(
        child: SafeArea(
          child: Column(
            children: [
              _header(c),
              _subjectChips(c),
              Expanded(child: _body(c)),
              if (_error != null) _errorBar(c),
              _quickActions(c),
              _inputBar(c),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(NoonColors c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          children: [
            IconBtn(
                icon: Icons.arrow_back,
                color: c.gold,
                onTap: () => Navigator.of(context).pop()),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('مساعد الدراسة',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  Text('نموذج مجاني · قد يخطئ',
                      style: TextStyle(fontSize: 11, color: c.muted)),
                ],
              ),
            ),
            IconBtn(
                icon: Icons.add_comment_outlined,
                color: c.teal,
                onTap: _newChat),
          ],
        ),
      );

  Widget _chip(NoonColors c, String text, bool sel) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          gradient: sel ? LinearGradient(colors: [c.gold, c.purple]) : null,
          color: sel ? null : c.fill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: sel ? Colors.transparent : c.border),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: sel ? c.onAccent : c.text,
          ),
        ),
      );

  Widget _subjectChips(NoonColors c) {
    final subs = _subjects();
    if (subs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text('المادة (اختياري):',
              style: TextStyle(fontSize: 11, color: c.muted)),
        ),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            itemCount: subs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final sel = subs[i] == _subject;
              return Pressable(
                hoverScale: 1.04,
                pressedScale: 0.95,
                onTap: () => setState(() => _subject = sel ? null : subs[i]),
                child: _chip(c, subs[i], sel),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _body(NoonColors c) {
    if (!_loaded) {
      return Center(child: CircularProgressIndicator(color: c.gold));
    }
    if (_msgs.isEmpty) return _empty(c);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
      itemCount: _msgs.length,
      itemBuilder: (_, i) => _message(c, _msgs[i], i == _msgs.length - 1),
    );
  }

  Widget _empty(NoonColors c) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome, color: c.gold, size: 40),
              const SizedBox(height: 14),
              const Text('أهلاً! أنا مساعد NOON',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Text(
                'اسألني عن دروسك: شرح، اختبار، تلخيص، حل مسائل بمعادلات، '
                'أو تقسيم وقت الدراسة.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, height: 1.6),
              ),
              const SizedBox(height: 16),
              Text(
                'الخدمة مجانية وممكن تحفظ الأسئلة عند مزوّدين خارجيين، '
                'فلا ترسل معلومات خاصة. وراجع الأجوبة مع كتابك.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: c.gold, height: 1.6),
              ),
            ],
          ),
        ),
      );

  Widget _message(NoonColors c, ChatMsg m, bool last) {
    if (m.role == 'user') {
      return Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Container(
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
                start: BorderSide(color: c.gold, width: 3)),
          ),
          child: Text(
            m.content,
            style: TextStyle(
              fontSize: 16,
              height: 1.55,
              fontWeight: FontWeight.w600,
              color: c.text,
            ),
          ),
        ),
      );
    }
    final streaming = _busy && last;
    final typing = streaming && m.content.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 14, color: c.gold),
              const SizedBox(width: 6),
              Text('NOON',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w700,
                    color: c.muted,
                  )),
            ],
          ),
          const SizedBox(height: 8),
          if (typing)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TypingDots(color: c.gold),
            )
          else
            MarkdownView(m.content, fontSize: 16),
          if (!streaming && m.content.isNotEmpty)
            Pressable(
              onTap: () => _copy(m.content),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.copy_rounded, size: 14, color: c.muted),
                    const SizedBox(width: 5),
                    Text('نسخ',
                        style: TextStyle(fontSize: 11, color: c.muted)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _errorBar(NoonColors c) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
        child: Container(
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
                start: BorderSide(color: c.gold, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_error!, style: TextStyle(color: c.gold, fontSize: 13)),
              const SizedBox(height: 8),
              Pressable(
                onTap: _retry,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh, size: 16, color: c.teal),
                    const SizedBox(width: 6),
                    Text('إعادة المحاولة',
                        style: TextStyle(
                            color: c.teal, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _quickActions(NoonColors c) {
    const items = <(String, String)>[
      ('today', 'شو عندي اليوم؟'),
      ('quiz', 'اختبرني'),
      ('plan', 'قسّم الصفحات'),
      ('explain', 'اشرحلي'),
      ('summary', 'لخّص'),
      ('solve', 'حل مسألة'),
    ];
    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _hint.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_hint,
                      style: TextStyle(fontSize: 12, color: c.gold)),
                ),
        ),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _busy ? 0.45 : 1,
              child: Pressable(
                hoverScale: 1.05,
                pressedScale: 0.94,
                onTap: () => _quick(items[i].$1),
                child: _chip(c, items[i].$2, false),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sendButton(NoonColors c, bool canSend) {
    final enabled = _busy || canSend;
    return Pressable(
      hoverScale: 1.08,
      pressedScale: 0.88,
      onTap: enabled
          ? (_busy ? () => _cx?.cancel() : () => _send(_ctl.text))
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: enabled ? [c.gold, c.purple] : [c.border, c.border],
          ),
          boxShadow: enabled
              ? [BoxShadow(color: c.gold.withOpacity(0.45), blurRadius: 14)]
              : const <BoxShadow>[],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (w, a) => ScaleTransition(
            scale: a,
            child: FadeTransition(opacity: a, child: w),
          ),
          child: Icon(
            _busy ? Icons.stop_rounded : Icons.arrow_upward_rounded,
            key: ValueKey<bool>(_busy),
            color: enabled ? c.onAccent : c.muted,
          ),
        ),
      ),
    );
  }

  Widget _inputBar(NoonColors c) {
    final active = _focus.hasFocus || _inputHover;
    final canSend = _ctl.text.trim().isNotEmpty;
    final bg = c.dark ? const Color(0xFF2B1D47) : Colors.white;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: MouseRegion(
        onEnter: (_) => setState(() => _inputHover = true),
        onExit: (_) => setState(() => _inputHover = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(1.6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              colors: active
                  ? [c.gold, c.purple, c.teal]
                  : [c.border, c.border, c.border],
            ),
            boxShadow: active
                ? [BoxShadow(color: c.purple.withOpacity(0.4), blurRadius: 22)]
                : const <BoxShadow>[],
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.bottomCenter,
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(26.4),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctl,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 6,
                      cursorColor: c.gold,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: c.text, fontSize: 16),
                      decoration: InputDecoration(
                        hintText: 'اكتب سؤالك…',
                        hintStyle: TextStyle(color: c.muted),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: _sendButton(c, canSend),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
