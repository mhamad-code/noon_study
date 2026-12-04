import 'dart:async';
import 'book_store.dart';
import 'books.dart';
import 'chat_api.dart';
import 'chat_store.dart';

String _clip(String s, int n) => s.length <= n ? s : '${s.substring(0, n)}…';

Future<String> _collect(Stream<String> s) async {
  final b = StringBuffer();
  await for (final c in s) {
    b.write(c);
  }
  return b.toString();
}

/// الوكيل: بيجاوب من الكتاب فقط.
/// - "كم درس؟" بيجاوب منه التطبيق من الفهرس بدون نموذج
/// - "لخّص درس" بيلخص صفحات الدرس على أجزاء ثم بيدمجها
/// - غير هيك: بيجيب أنسب صفحات الكتاب وبيرسلها للنموذج مع تعليمات صارمة
/// - إذا ما لقى صفحات مناسبة: بيرد التطبيق بدون ما يسأل النموذج
Stream<String> bookRespond({
  required BookIndex book,
  required String query,
  required List<ChatMsg> history,
  required ChatCanceller cx,
  required void Function(String) onStatus,
}) async* {
  final intent = book.detectIntent(query);

  if (intent.kind == IntentKind.list) {
    yield book.unitsTable();
    return;
  }

  if (intent.kind == IntentKind.summary) {
    if (intent.pages.isEmpty) {
      yield book.pickUnitMessage();
      return;
    }
    yield* _summarize(book, intent, cx, onStatus);
    return;
  }

  // سؤال عادي: بحث بالكتاب
  String? prev;
  for (var i = history.length - 1; i >= 0; i--) {
    if (history[i].role == 'user') {
      prev = history[i].content;
      break;
    }
  }
  var rq = query;
  if (searchTerms(query, query: true).length < 2 && prev != null) {
    rq = '$prev $query'; // سؤال متابعة قصير
  }
  final hits = book.retrieve(rq, k: 5);
  if (hits.isEmpty) {
    yield book.notFoundMessage();
    return;
  }
  final pages = [for (final h in hits) h.page]
    ..sort((a, b) => a.n.compareTo(b.n));
  final recent =
      history.length > 4 ? history.sublist(history.length - 4) : history;
  final msgs = <Map<String, String>>[
    {'role': 'system', 'content': buildBookSystemPrompt(book, pages)},
    for (final m in recent)
      if (m.content.trim().isNotEmpty)
        {'role': m.role, 'content': _clip(m.content, 700)},
    {'role': 'user', 'content': query},
  ];
  onStatus('عم أقرأ من الكتاب…');
  final buf = StringBuffer();
  await for (final c
      in chatStream(msgs, cx, temperature: 0.2, maxTokens: 1800)) {
    buf.write(c);
    yield c;
  }
  if (cx.cancelled) return;
  if (!buf.toString().contains('ما لقيت')) {
    yield '\n\n---\n${sourcesLine([for (final p in pages) p.n])}';
  }
}

Stream<String> _summarize(BookIndex book, BookIntent it, ChatCanceller cx,
    void Function(String) onStatus) async* {
  final base = '${book.slug}:${book.shortSha}:${it.cacheId}';
  final nums = [for (final p in it.pages) p.n];

  final cached = await BookCache.get('sum:$base');
  if (cached != null && cached.trim().isNotEmpty) {
    yield cached;
    yield '\n\n---\n${sourcesLine(nums)} · ملخص محفوظ';
    return;
  }

  final chunks = chunkPages(it.pages);
  final out = StringBuffer();

  if (chunks.length <= 1) {
    onStatus('عم ألخّص «${it.label}»…');
    final msgs = <Map<String, String>>[
      {
        'role': 'system',
        'content': buildSummarySystemPrompt(book, it.pages, it.label)
      },
      {'role': 'user', 'content': summaryChunkRequest},
    ];
    await for (final c
        in chatStream(msgs, cx, temperature: 0.2, maxTokens: 1800)) {
      out.write(c);
      yield c;
    }
  } else {
    final parts = <String>[];
    for (var i = 0; i < chunks.length; i++) {
      if (cx.cancelled) return;
      onStatus('عم أقرأ الجزء ${i + 1} من ${chunks.length}…');
      final ck = 'ck:$base:$i';
      var part = await BookCache.get(ck);
      if (part == null || part.trim().isEmpty) {
        final msgs = <Map<String, String>>[
          {
            'role': 'system',
            'content': buildSummarySystemPrompt(book, chunks[i], it.label)
          },
          {'role': 'user', 'content': summaryChunkRequest},
        ];
        part = await _collect(
            chatStream(msgs, cx, temperature: 0.2, maxTokens: 900));
        if (cx.cancelled) return;
        await BookCache.put(ck, part);
      }
      parts.add(part);
    }
    onStatus('عم أدمج الملخص…');
    final msgs = <Map<String, String>>[
      {'role': 'system', 'content': buildMergeSystemPrompt(book, it.label, parts)},
      {'role': 'user', 'content': mergeRequest},
    ];
    await for (final c
        in chatStream(msgs, cx, temperature: 0.2, maxTokens: 1800)) {
      out.write(c);
      yield c;
    }
  }
  if (cx.cancelled) return;
  final text = out.toString();
  if (text.trim().isNotEmpty) await BookCache.put('sum:$base', text);
  yield '\n\n---\n${sourcesLine(nums)}';
}
