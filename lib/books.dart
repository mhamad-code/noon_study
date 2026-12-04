import 'dart:math' as math;

// ---------------------------------------------------------------------------
// نماذج الكتاب
// ---------------------------------------------------------------------------
class BookUnit {
  final String title;
  final int from;
  final int to;
  const BookUnit(this.title, this.from, this.to);
  int get count => to - from + 1;
}

class BookPage {
  final int n;
  final String text;
  final List<String> formulas;
  const BookPage(this.n, this.text, this.formulas);
}

class BookHit {
  final BookPage page;
  final double score;
  const BookHit(this.page, this.score);
}

enum IntentKind { list, summary, qa }

class BookIntent {
  final IntentKind kind;
  final String label; // اسم الدرس أو "ص 45–54"
  final String cacheId; // مفتاح حفظ الملخص
  final List<BookPage> pages;
  const BookIntent(
    this.kind, {
    this.label = '',
    this.cacheId = '',
    this.pages = const <BookPage>[],
  });
}

// ---------------------------------------------------------------------------
// تطبيع العربي والبحث
// ---------------------------------------------------------------------------
String normalizeAr(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    var c = r;
    if (c >= 0x0660 && c <= 0x0669) {
      c = 0x30 + (c - 0x0660);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      c = 0x30 + (c - 0x06F0);
    }
    if ((c >= 0x064B && c <= 0x0652) ||
        c == 0x0670 ||
        c == 0x0640 ||
        c == 0x0653) {
      continue;
    }
    if (c == 0x0623 || c == 0x0625 || c == 0x0622 || c == 0x0671) {
      c = 0x0627;
    } else if (c == 0x0649) {
      c = 0x064A;
    } else if (c == 0x0629) {
      c = 0x0647;
    } else if (c == 0x0624) {
      c = 0x0648;
    } else if (c == 0x0626) {
      c = 0x064A;
    }
    final isAr = c >= 0x0621 && c <= 0x064A;
    final isDigit = c >= 0x30 && c <= 0x39;
    var isLat = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
    if (isLat && c <= 0x5A) c += 32;
    if (isAr || isDigit || isLat) {
      b.writeCharCode(c);
    } else {
      b.write(' ');
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _hasArabic(String s) {
  for (final r in s.runes) {
    if (r >= 0x0621 && r <= 0x064A) return true;
  }
  return false;
}

String stemAr(String t) {
  var w = t;
  if (w.length > 4 &&
      (w.startsWith('وال') ||
          w.startsWith('بال') ||
          w.startsWith('كال') ||
          w.startsWith('فال'))) {
    w = w.substring(3);
  } else if (w.length > 3 && (w.startsWith('ال') || w.startsWith('لل'))) {
    w = w.substring(2);
  }
  if (w.length > 5) {
    for (final s in const ['ات', 'ون', 'ين', 'ان', 'يه', 'ها']) {
      if (w.endsWith(s)) {
        w = w.substring(0, w.length - 2);
        break;
      }
    }
  } else if (w.length > 4 && w.endsWith('ه')) {
    w = w.substring(0, w.length - 1);
  }
  return w;
}

String _st(String w) => stemAr(normalizeAr(w));

final Set<String> _stop = {
  for (final w in const [
    'في', 'من', 'على', 'الى', 'عن', 'ما', 'ماذا', 'هو', 'هي', 'هذا', 'هذه',
    'ذلك', 'تلك', 'ان', 'او', 'ثم', 'كل', 'قد', 'لا', 'لم', 'لن', 'التي',
    'الذي', 'الذين', 'كان', 'يكون', 'بين', 'عند', 'حتى', 'اذا', 'كما', 'مع',
    'هل', 'كيف', 'لماذا', 'متى', 'اين', 'كم', 'اي', 'يا', 'لي', 'لك', 'لنا',
    'انا', 'انت', 'نحن', 'ماهو', 'ماهي', 'بدي', 'بدك', 'ممكن', 'لو', 'سمحت',
    'فضلك', 'عدد', 'هات', 'اعطني', 'اعطيني', 'اعط', 'اشرح', 'اشرحلي', 'شرح',
    'عرف', 'عرفلي', 'اذكر', 'اكتب', 'اوجد', 'احسب', 'حل', 'وضح', 'اعرض',
    'لخص', 'لخصلي', 'اسماء', 'قائمة',
  ])
    normalizeAr(w),
};

final Set<String> _unitWords = {
  for (final w in const [
    'درس', 'دروس', 'وحدة', 'وحدات', 'فصل', 'فصول', 'باب', 'ابواب'
  ])
    _st(w),
};

final Set<String> _sumWords = {
  for (final w in const ['لخص', 'لخصلي', 'تلخيص', 'ملخص', 'اختصر', 'لخصه'])
    _st(w),
};

final Set<String> _explainWords = {
  for (final w in const ['اشرح', 'اشرحلي', 'شرح']) _st(w),
};

final Set<String> _countWords = {
  for (final w in const ['كم', 'عدد']) _st(w),
};

final Set<String> _listWords = {
  for (final w in const ['فهرس', 'محتويات', 'فهرست']) _st(w),
};

final Set<String> _noise = {
  for (final w in const [
    'لخص', 'لخصلي', 'تلخيص', 'ملخص', 'اختصر', 'لخصه', 'درس', 'دروس', 'وحدة',
    'وحدات', 'فصل', 'فصول', 'باب', 'كتاب', 'موضوع', 'الكتاب', 'اشرح',
  ])
    _st(w),
};

final Map<String, int> _ordinals = () {
  const base = [
    'اول', 'ثاني', 'ثالث', 'رابع', 'خامس', 'سادس', 'سابع', 'ثامن', 'تاسع',
    'عاشر'
  ];
  final m = <String, int>{};
  for (var i = 0; i < base.length; i++) {
    final b = normalizeAr(base[i]);
    for (final v in [b, 'ال$b', '${b}ه', 'ال${b}ه', '${b}ي', 'ال${b}ي']) {
      m[v] = i + 1;
    }
  }
  return m;
}();

int? _ordinal(String tok) {
  final d = int.tryParse(tok);
  if (d != null) return d;
  return _ordinals[tok];
}

List<String> searchTerms(String text, {bool query = false}) {
  final out = <String>[];
  for (final t in normalizeAr(text).split(' ')) {
    if (t.length < 2) continue;
    if (query && _stop.contains(t)) continue;
    final s = _hasArabic(t) ? stemAr(t) : t;
    if (s.length >= 2) out.add(s);
  }
  return out;
}

Set<String> _tri(String w) {
  final s = '^$w\$';
  return {for (var i = 0; i + 3 <= s.length; i++) s.substring(i, i + 3)};
}

String _digitsToAscii(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

final RegExp _pageRe = RegExp(
    r'(?:^|[\s(\[،,:؛])(?:صفحات|صفحة|صفحه|ص)\s*\.?\s*(\d{1,3})(?:\s*(?:-|–|—|الى|إلى|الي|لحد|حتى)\s*(\d{1,3}))?');

class SearchResult {
  final List<BookHit> hits;
  final int terms;
  final bool found;
  const SearchResult(this.hits, this.terms, this.found);
}

class _Sc {
  final int i;
  final double s;
  final int cov;
  _Sc(this.i, this.s, this.cov);
}

// ---------------------------------------------------------------------------
// الفهرس
// ---------------------------------------------------------------------------
class BookIndex {
  final String subject;
  final String slug;
  final String sha;
  final int pagesTotal;
  final List<BookUnit> units;
  final List<BookPage> pages;

  final Map<int, BookPage> _byN = {};
  final List<Map<String, int>> _tf = [];
  final List<int> _len = [];
  final Map<String, int> _df = {};
  double _avg = 1;
  Map<String, Set<String>>? _vocab;

  static const double _k1 = 1.4;
  static const double _b = 0.75;

  BookIndex({
    required this.subject,
    required this.slug,
    required this.sha,
    required this.pagesTotal,
    required this.units,
    required this.pages,
  }) {
    var total = 0;
    for (final p in pages) {
      _byN[p.n] = p;
      final ts = searchTerms(p.text);
      for (final f in p.formulas) {
        ts.addAll(searchTerms(f));
      }
      final tf = <String, int>{};
      for (final t in ts) {
        tf[t] = (tf[t] ?? 0) + 1;
      }
      for (final t in tf.keys) {
        _df[t] = (_df[t] ?? 0) + 1;
      }
      _tf.add(tf);
      _len.add(ts.length);
      total += ts.length;
    }
    _avg = pages.isEmpty ? 1 : math.max(1, total / pages.length);
  }

  factory BookIndex.fromJson(Map<String, dynamic> j) {
    final units = <BookUnit>[];
    final ru = j['units'];
    if (ru is List) {
      for (final u in ru) {
        if (u is Map && u['from'] is num && u['to'] is num) {
          units.add(BookUnit((u['title'] ?? '').toString(),
              (u['from'] as num).toInt(), (u['to'] as num).toInt()));
        }
      }
    }
    final pages = <BookPage>[];
    final rp = j['pages'];
    if (rp is List) {
      for (final p in rp) {
        if (p is Map && p['n'] is num) {
          final f = p['f'];
          pages.add(BookPage(
            (p['n'] as num).toInt(),
            (p['t'] ?? '').toString(),
            f is List ? [for (final x in f) x.toString()] : const <String>[],
          ));
        }
      }
    }
    pages.sort((a, b) => a.n.compareTo(b.n));
    return BookIndex(
      subject: (j['subject'] ?? '').toString(),
      slug: (j['slug'] ?? '').toString(),
      sha: (j['sha'] ?? '').toString(),
      pagesTotal: (j['pages_total'] is num)
          ? (j['pages_total'] as num).toInt()
          : pages.length,
      units: units,
      pages: pages,
    );
  }

  String get shortSha => sha.length >= 8 ? sha.substring(0, 8) : sha;

  BookPage? pageByNumber(int n) => _byN[n];

  BookUnit? unitOfPage(int n) {
    for (final u in units) {
      if (n >= u.from && n <= u.to) return u;
    }
    return null;
  }

  List<BookPage> pagesOfUnit(BookUnit u) =>
      [for (final p in pages) if (p.n >= u.from && p.n <= u.to) p];

  double _idf(String w) {
    final df = _df[w] ?? 0;
    final n = pages.length;
    return math.log(1 + (n - df + 0.5) / (df + 0.5));
  }

  List<MapEntry<String, double>> _fuzzy(String t) {
    final vocab = _vocab ??= {for (final w in _df.keys) w: _tri(w)};
    final tv = _tri(t);
    final cands = <MapEntry<String, double>>[];
    vocab.forEach((w, tw) {
      if ((w.length - t.length).abs() > 2) return;
      var inter = 0;
      for (final g in tv) {
        if (tw.contains(g)) inter++;
      }
      final d = 2 * inter / (tv.length + tw.length);
      if (d >= 0.6) cands.add(MapEntry(w, d));
    });
    cands.sort((a, b) => b.value.compareTo(a.value));
    return cands.take(2).toList();
  }

  static bool _accept(double score, int cov, int terms) {
    if (terms == 1) return cov >= 1 && score >= 6.5;
    if (terms <= 6) return cov >= (terms + 1) ~/ 2 && score >= 5.5;
    return cov >= 3 && score >= 8;
  }

  SearchResult search(String query, {int k = 5}) {
    final uniq = <String>[];
    for (final t in searchTerms(query, query: true)) {
      if (!uniq.contains(t)) uniq.add(t);
    }
    if (uniq.isEmpty || pages.isEmpty) return const SearchResult([], 0, false);

    final matches = <List<MapEntry<String, double>>>[];
    for (final t in uniq) {
      matches.add(_df.containsKey(t) ? [MapEntry(t, 1.0)] : _fuzzy(t));
    }

    final scored = <_Sc>[];
    for (var i = 0; i < pages.length; i++) {
      final tf = _tf[i];
      final dl = _len[i];
      var s = 0.0;
      var cov = 0;
      for (final ms in matches) {
        var hit = false;
        for (final m in ms) {
          final f = tf[m.key];
          if (f != null && f > 0) {
            s += m.value *
                _idf(m.key) *
                f *
                (_k1 + 1) /
                (f + _k1 * (1 - _b + _b * dl / _avg));
            hit = true;
          }
        }
        if (hit) cov++;
      }
      if (s > 0) scored.add(_Sc(i, s, cov));
    }
    scored.sort((a, b) => b.s.compareTo(a.s));
    if (scored.isEmpty) return SearchResult(const [], uniq.length, false);

    var ok = false;
    for (final c in scored.take(3)) {
      if (_accept(c.s, c.cov, uniq.length)) {
        ok = true;
        break;
      }
    }
    if (!ok) return SearchResult(const [], uniq.length, false);

    final top = scored.first.s;
    final hits = <BookHit>[];
    for (final c in scored) {
      if (hits.length >= k) break;
      if (c.s < top * 0.45 && hits.length >= 2) break;
      hits.add(BookHit(pages[c.i], c.s));
    }
    return SearchResult(hits, uniq.length, true);
  }

  // ---------------- صفحات مذكورة بالسؤال ----------------
  List<int> pageRefs(String query) {
    final q = _digitsToAscii(query);
    final out = <int>[];
    for (final m in _pageRe.allMatches(q)) {
      var a = int.parse(m.group(1)!);
      var b = m.group(2) != null ? int.parse(m.group(2)!) : a;
      if (b < a) {
        final t = a;
        a = b;
        b = t;
      }
      if (b - a > 11) b = a + 11;
      for (var n = a; n <= b; n++) {
        if (_byN.containsKey(n) && !out.contains(n)) out.add(n);
      }
    }
    return out;
  }

  String stripPageRefs(String query) =>
      _digitsToAscii(query).replaceAll(_pageRe, ' ');

  /// صفحات الكتاب المناسبة للسؤال (الصفحات المذكورة أولاً ثم نتائج البحث)
  List<BookHit> retrieve(String query, {int k = 5}) {
    final out = <BookHit>[];
    for (final n in pageRefs(query)) {
      final p = _byN[n];
      if (p != null) out.add(BookHit(p, 999));
    }
    final sr = search(stripPageRefs(query), k: k);
    if (sr.found) {
      for (final h in sr.hits) {
        if (out.length >= k + 2) break;
        if (!out.any((o) => o.page.n == h.page.n)) out.add(h);
      }
    }
    return out;
  }

  // ---------------- الدروس ----------------
  BookUnit? resolveUnit(String query) {
    final toks =
        normalizeAr(query).split(' ').where((t) => t.isNotEmpty).toList();
    for (var i = 0; i < toks.length; i++) {
      if (_unitWords.contains(stemAr(toks[i]))) {
        for (final j in [i + 1, i - 1]) {
          if (j < 0 || j >= toks.length) continue;
          final n = _ordinal(toks[j]);
          if (n != null && n >= 1 && n <= units.length) return units[n - 1];
        }
      }
    }
    final qTerms = searchTerms(query, query: true)
        .where((t) => !_noise.contains(t))
        .toSet();
    final m = _titleMatch(qTerms);
    if (m.idx >= 0 && m.best >= 0.9 && m.best > m.second + 0.01) {
      return units[m.idx];
    }
    return null;
  }

  ({int idx, double best, double second}) _titleMatch(Set<String> qTerms) {
    if (qTerms.isEmpty || units.isEmpty) return (idx: -1, best: 0, second: 0);
    final titleTerms = [for (final u in units) searchTerms(u.title).toSet()];
    final dfT = <String, int>{};
    for (final s in titleTerms) {
      for (final t in s) {
        dfT[t] = (dfT[t] ?? 0) + 1;
      }
    }
    var best = 0.0;
    var second = 0.0;
    var bi = -1;
    for (var i = 0; i < units.length; i++) {
      var sc = 0.0;
      for (final t in qTerms) {
        if (titleTerms[i].contains(t)) sc += 1 / dfT[t]!;
      }
      if (sc > best) {
        second = best;
        best = sc;
        bi = i;
      } else if (sc > second) {
        second = sc;
      }
    }
    return (idx: bi, best: best, second: second);
  }

  BookIntent detectIntent(String query) {
    final toks =
        normalizeAr(query).split(' ').where((t) => t.isNotEmpty).toList();
    final stems = {for (final t in toks) stemAr(t)};
    bool any(Set<String> w) => stems.any(w.contains);

    final unitWord = any(_unitWords);
    final refs = pageRefs(query);
    final unit = resolveUnit(query);
    final content = searchTerms(stripPageRefs(query), query: true)
        .where((t) => !_noise.contains(t) && _ordinal(t) == null)
        .toList();

    final isSum =
        any(_sumWords) || (any(_explainWords) && unitWord && unit != null);

    if (isSum) {
      if (unit != null) {
        final tt = searchTerms(unit.title).toSet();
        if (content.every(tt.contains)) {
          final idx = units.indexOf(unit) + 1;
          return BookIntent(IntentKind.summary,
              label: unit.title,
              cacheId: 'u$idx',
              pages: pagesOfUnit(unit));
        }
      }
      if (refs.isNotEmpty) {
        final ps = [for (final n in refs) _byN[n]!];
        return BookIntent(IntentKind.summary,
            label: 'ص ${refs.first}–${refs.last}',
            cacheId: 'p${refs.first}_${refs.last}',
            pages: ps);
      }
      if (unit == null && content.isNotEmpty) {
        // الطلب بينطبق على أكتر من درس (مثل: الكيمياء التحليلية) -> خلّيه يختار
        if (_titleMatch(content.toSet()).best >= 0.5) {
          return const BookIntent(IntentKind.summary);
        }
      }
      if (unitWord || content.isEmpty) {
        return const BookIntent(IntentKind.summary);
      }
      return const BookIntent(IntentKind.qa);
    }

    final asksList = (any(_countWords) && unitWord) ||
        any(_listWords) ||
        (unitWord && content.isEmpty && refs.isEmpty);
    if (asksList) return const BookIntent(IntentKind.list);
    return const BookIntent(IntentKind.qa);
  }

  // ---------------- رسائل جاهزة ----------------
  String unitsTable() {
    final b = StringBuffer();
    b.writeln(
        '📖 **كتاب $subject** — $pagesTotal صفحة، ${units.length} دروس:\n');
    b.writeln('| # | الدرس | الصفحات | عدد الصفحات |');
    b.writeln('|---|---|---|---|');
    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      b.writeln('| ${i + 1} | ${u.title} | ${u.from}–${u.to} | ${u.count} |');
    }
    b.writeln(
        '\nلتلخيص درس اكتب مثلاً: **لخّص الدرس 3**، أو اضغط زر «لخّص درس».');
    return b.toString();
  }

  String pickUnitMessage() => 'أي درس بدك ألخّصلك؟ 📖\n\n${unitsTable()}';

  String notFoundMessage() {
    return 'ما لقيت هالشي بكتاب **$subject**. 📖\n\n'
        '- جرّب صياغة تانية بكلمات من الكتاب\n'
        '- أو اضغط «دروس الكتاب» لتشوف المواضيع\n'
        '- أو اكتب رقم الصفحة، مثل: **اشرح ص 60**';
  }
}

// ---------------------------------------------------------------------------
// بناء التعليمات والسياق للنموذج
// ---------------------------------------------------------------------------
String _clip(String s, int n) => s.length <= n ? s : '${s.substring(0, n)}…';

String pageBlock(BookIndex book, BookPage p) {
  final u = book.unitOfPage(p.n);
  final b = StringBuffer();
  b.writeln('[صفحة ${p.n}${u == null ? '' : ' — الدرس: ${u.title}'}]');
  b.writeln(_clip(p.text, 2200));
  if (p.formulas.isNotEmpty) {
    b.writeln('المعادلات والرموز (من ملف الكتاب مباشرة):');
    for (final f in p.formulas.take(12)) {
      b.writeln('- $f');
    }
  }
  return b.toString();
}

const String _formatRules =
    'التنسيق: Markdown مع جداول عند الحاجة. المعادلات بصيغة LaTeX: داخل السطر بين \$ و \$ '
    'والمعادلة المستقلة بين \$\$ و \$\$ بسطر لوحدها. ممنوع كتابة الأس أو الكسر كنص عادي.';

String _rules(BookIndex book) => 'أنت "مساعد NOON". وظيفتك تجاوب الطالب من كتاب "${book.subject}" فقط.\n'
    'قواعد صارمة:\n'
    '1. جاوب واحل اعتماداً على «مقاطع الكتاب» أدناه فقط. ممنوع تستخدم أي معلومة أو قانون أو مثال من خارجها، حتى لو كنت تعرفه.\n'
    '2. إذا الجواب أو الحل مش موجود بالمقاطع، اكتب: "ما لقيت هالشي بالكتاب." واقترح على الطالب يسأل بصيغة تانية. لا تجاوب من عندك. وإذا الجزء الأكبر موجود جاوب عليه وقل إن الباقي مش موجود.\n'
    '3. اذكر رقم الصفحة بين قوسين بعد كل معلومة، مثل (ص 60).\n'
    '4. نص المقاطع جاي من OCR وفيه أخطاء إملائية: صحّحها بهدوء بدون ما تغيّر المعنى. قسم "المعادلات والرموز" أدق من النص لأنه من ملف الكتاب مباشرة.\n'
    '5. بالحل: استخدم القوانين والطرق الموجودة بالمقاطع فقط، واكتب كل خطوة بمعادلة LaTeX مستقلة.\n'
    '6. جاوب بالعربية البسيطة وباختصار.\n'
    '$_formatRules\n';

String buildBookSystemPrompt(BookIndex book, List<BookPage> pages) {
  final b = StringBuffer(_rules(book));
  b.writeln('\nمقاطع الكتاب:');
  for (final p in pages) {
    b.writeln(pageBlock(book, p));
  }
  return b.toString();
}

String buildSummarySystemPrompt(
    BookIndex book, List<BookPage> pages, String label) {
  final b = StringBuffer(_rules(book));
  b.writeln('\nالمطلوب: تلخيص «$label» من مقاطع الكتاب التالية فقط، بدون أي إضافة من خارجها.');
  b.writeln('\nمقاطع الكتاب:');
  for (final p in pages) {
    b.writeln(pageBlock(book, p));
  }
  return b.toString();
}

const String summaryChunkRequest =
    'لخّص هالمقاطع بنقاط واضحة: التعاريف والمفاهيم، القوانين والمعادلات (LaTeX)، '
    'الأمثلة المحلولة وطريقة حلها. اذكر أرقام الصفحات.';

String buildMergeSystemPrompt(BookIndex book, String label, List<String> parts) {
  final b = StringBuffer(_rules(book));
  b.writeln('\nالمطلوب: دمج الملخصات الجزئية التالية بملخص واحد منظم لـ «$label». '
      'لا تضف أي معلومة غير موجودة فيها.');
  for (var i = 0; i < parts.length; i++) {
    b.writeln('\n--- ملخص جزئي ${i + 1} ---\n${parts[i]}');
  }
  return b.toString();
}

const String mergeRequest =
    'اجمعها بملخص واحد: عناوين، تعاريف، قوانين ومعادلات (LaTeX)، أمثلة، وأهم النقاط للحفظ. اذكر الصفحات.';

List<List<BookPage>> chunkPages(List<BookPage> pages, {int maxChars = 7000}) {
  final out = <List<BookPage>>[];
  var cur = <BookPage>[];
  var n = 0;
  for (final p in pages) {
    final sz = math.min(p.text.length, 2200) + p.formulas.take(12).join().length;
    if (cur.isNotEmpty && n + sz > maxChars) {
      out.add(cur);
      cur = <BookPage>[];
      n = 0;
    }
    cur.add(p);
    n += sz;
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

String sourcesLine(List<int> pages) {
  final ps = [...pages]..sort();
  final u = <int>[];
  for (final p in ps) {
    if (!u.contains(p)) u.add(p);
  }
  return '📖 *المصدر: ص ${u.join('، ')}*';
}
