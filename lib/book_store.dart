import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'books.dart';
import 'config.dart';

/// بيحمّل ملف من المستودع: بيجرب GitHub API ثم Raw ثم jsDelivr
/// (بعض الشبكات بتحجب raw.githubusercontent.com)
Future<String?> fetchRepoText(String path,
    {Duration timeout = const Duration(seconds: 25)}) async {
  final bust = DateTime.now().millisecondsSinceEpoch;
  final urls = <(String, bool)>[
    (
      'https://api.github.com/repos/$githubUser/$githubRepo/contents/$path?ref=main&t=$bust',
      true
    ),
    (
      'https://raw.githubusercontent.com/$githubUser/$githubRepo/main/$path?t=$bust',
      false
    ),
    ('https://cdn.jsdelivr.net/gh/$githubUser/$githubRepo@main/$path', false),
  ];
  for (final (url, api) in urls) {
    try {
      final r = await http.get(
        Uri.parse(url),
        headers: api ? {'Accept': 'application/vnd.github.raw+json'} : null,
      ).timeout(timeout);
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
        return utf8.decode(r.bodyBytes);
      }
    } catch (_) {}
  }
  return null;
}

class BookInfo {
  final String subject;
  final String slug;
  final String file;
  final String sha;
  const BookInfo(this.subject, this.slug, this.file, this.sha);
}

class BookLoad {
  final BookIndex? book;
  final bool exists; // في كتاب بهالمادة بالمستودع؟
  final bool fromCache;
  final String? error;
  const BookLoad({
    this.book,
    this.exists = false,
    this.fromCache = false,
    this.error,
  });
}

String _pack(String s) => base64.encode(gzip.encode(utf8.encode(s)));
String _unpack(String s) => utf8.decode(gzip.decode(base64.decode(s)));

List<BookInfo> _parseManifest(String? txt) {
  if (txt == null) return const [];
  try {
    final j = jsonDecode(txt);
    final list = (j is Map) ? j['books'] : null;
    if (list is! List) return const [];
    final out = <BookInfo>[];
    for (final e in list) {
      if (e is Map && e['subject'] != null && e['file'] != null) {
        out.add(BookInfo(
          e['subject'].toString(),
          (e['slug'] ?? '').toString(),
          e['file'].toString(),
          (e['sha'] ?? '').toString(),
        ));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

class BookStore {
  static const _manifestKey = 'bk_manifest';

  static BookIndex? _fromCached(String cached) {
    try {
      final bar = cached.indexOf('|');
      if (bar < 0) return null;
      final j = jsonDecode(_unpack(cached.substring(bar + 1)));
      return BookIndex.fromJson(j as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// بيحمّل كتاب المادة (من الكاش إذا ما تغيّر، وإلا من GitHub)
  static Future<BookLoad> load(String subject) async {
    final prefs = await SharedPreferences.getInstance();
    var infos = _parseManifest(prefs.getString(_manifestKey));
    final txt = await fetchRepoText('.agent/index/manifest.json');
    if (txt != null) {
      final fresh = _parseManifest(txt);
      if (fresh.isNotEmpty) {
        infos = fresh;
        await prefs.setString(_manifestKey, txt);
      }
    }
    if (infos.isEmpty) {
      return BookLoad(
          error: txt == null ? 'تعذر تحميل قائمة الكتب (تأكد من الإنترنت)' : null);
    }
    final want = normalizeAr(subject);
    BookInfo? info;
    for (final i in infos) {
      if (normalizeAr(i.subject) == want) info = i;
    }
    if (info == null) return const BookLoad();

    final key = 'bk_${info.slug}';
    final cached = prefs.getString(key);
    if (cached != null && cached.startsWith('${info.sha}|')) {
      final b = _fromCached(cached);
      if (b != null) return BookLoad(book: b, exists: true, fromCache: true);
    }
    final body = await fetchRepoText('.agent/index/${info.file}',
        timeout: const Duration(seconds: 40));
    if (body != null) {
      try {
        final b = BookIndex.fromJson(jsonDecode(body) as Map<String, dynamic>);
        await prefs.setString(key, '${info.sha}|${_pack(body)}');
        return BookLoad(book: b, exists: true);
      } catch (_) {}
    }
    if (cached != null) {
      final b = _fromCached(cached);
      if (b != null) return BookLoad(book: b, exists: true, fromCache: true);
    }
    return BookLoad(exists: true, error: 'تعذر تحميل كتاب ${info.subject}');
  }
}

/// حفظ الملخصات (وأجزاؤها) حتى ما تنعاد ولا تستهلك الحد المجاني
class BookCache {
  static Future<String?> get(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getString('bs_$key');
    } catch (_) {
      return null;
    }
  }

  static Future<void> put(String key, String value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('bs_$key', value);
    } catch (_) {}
  }
}
