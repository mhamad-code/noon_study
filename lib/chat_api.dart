import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';

class ChatException implements Exception {
  final String message;
  ChatException(this.message);
  @override
  String toString() => message;
}

class ChatCanceller {
  bool cancelled = false;
  http.Client? _client;
  void cancel() {
    cancelled = true;
    _client?.close();
  }
}

class _Attempt {
  final String base;
  final String? auth;
  const _Attempt(this.base, this.auth);
}

final List<_Attempt> _attempts = [
  for (final b in chatBaseUrls) ...[_Attempt(b, null), _Attempt(b, 'anonymous')],
];

String _explain(int code, String body) {
  var snippet = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (snippet.length > 140) snippet = snippet.substring(0, 140);
  String head;
  if (code == 429) {
    head = 'وصلت للحد المجاني حالياً، جرّب بعد شوي';
  } else if (code == 401 || code == 403) {
    head = 'الخدمة رفضت الطلب بدون حساب';
  } else if (code == 402) {
    head = 'النموذج المجاني مش متاح حالياً';
  } else if (code >= 500) {
    head = 'الخدمة مشغولة، جرّب بعد شوي';
  } else {
    head = 'الخدمة رجّعت خطأ';
  }
  return snippet.isEmpty ? '$head (رمز $code)' : '$head (رمز $code)\n$snippet';
}

String _errText(dynamic e) {
  final s = (e is Map && e['message'] != null) ? e['message'].toString() : e.toString();
  return s.length > 120 ? s.substring(0, 120) : s;
}

String _delta(dynamic j) {
  if (j is! Map) return '';
  final ch = j['choices'];
  if (ch is! List || ch.isEmpty) return '';
  final first = ch[0];
  if (first is! Map) return '';
  final d = first['delta'];
  if (d is Map && d['content'] is String) return d['content'] as String;
  return '';
}

String _full(dynamic j) {
  if (j is! Map) return '';
  final ch = j['choices'];
  if (ch is! List || ch.isEmpty) return '';
  final first = ch[0];
  if (first is! Map) return '';
  final m = first['message'];
  if (m is Map && m['content'] is String) return m['content'] as String;
  return '';
}

/// بيرسل المحادثة ويرجّع الرد على دفعات (SSE). بيجرب أكتر من عنوان.
Stream<String> chatStream(
    List<Map<String, String>> messages, ChatCanceller cx,
    {double temperature = 0.6, int maxTokens = 1500}) async* {
  var lastErr = 'تعذر الاتصال بالخدمة';
  final dead = <String>{};
  for (final a in _attempts) {
    if (cx.cancelled) return;
    if (dead.contains(a.base)) continue;
    final client = http.Client();
    cx._client = client;
    var got = false;
    try {
      final req = http.Request('POST', Uri.parse('${a.base}/chat/completions'));
      req.headers['Content-Type'] = 'application/json';
      req.headers['Accept'] = 'text/event-stream';
      if (a.auth != null) req.headers['Authorization'] = 'Bearer ${a.auth}';
      req.body = jsonEncode({
        'model': chatModel,
        'messages': messages,
        'stream': true,
        'max_tokens': maxTokens,
        'temperature': temperature,
      });
      final resp = await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        final body = await resp.stream
            .bytesToString()
            .timeout(const Duration(seconds: 10));
        lastErr = _explain(resp.statusCode, body);
        if (resp.statusCode == 429) throw ChatException(lastErr);
        continue;
      }
      final ctype = (resp.headers['content-type'] ?? '').toLowerCase();
      if (ctype.contains('application/json')) {
        final body = await resp.stream.bytesToString();
        final j = jsonDecode(body);
        final text = _full(j);
        if (text.isNotEmpty) {
          yield text;
          return;
        }
        lastErr = (j is Map && j['error'] != null)
            ? 'الخدمة رجّعت خطأ: ${_errText(j['error'])}'
            : 'الرد وصل فاضي';
        continue;
      }
      final lines =
          resp.stream.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (cx.cancelled) return;
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data.isEmpty) continue;
        if (data == '[DONE]') break;
        dynamic j;
        try {
          j = jsonDecode(data);
        } catch (_) {
          continue;
        }
        if (j is Map && j['error'] != null) {
          lastErr = 'الخدمة رجّعت خطأ: ${_errText(j['error'])}';
          break;
        }
        final piece = _delta(j);
        if (piece.isNotEmpty) {
          got = true;
          yield piece;
        }
      }
      if (got) return;
      lastErr = 'الرد وصل فاضي، جرّب مرة ثانية';
    } on ChatException {
      rethrow;
    } on TimeoutException {
      if (cx.cancelled) return;
      if (got) throw ChatException('انقطع الاتصال أثناء الرد');
      lastErr = 'انتهت مهلة الاتصال بالخدمة';
      dead.add(a.base);
    } catch (_) {
      if (cx.cancelled) return;
      if (got) throw ChatException('انقطع الاتصال أثناء الرد');
      lastErr = 'تعذر الاتصال. تأكد من الإنترنت';
      dead.add(a.base);
    } finally {
      client.close();
    }
  }
  throw ChatException(lastErr);
}
