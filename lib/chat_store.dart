import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class ChatMsg {
  final String role; // user | assistant
  String content;
  ChatMsg(this.role, this.content);
  Map<String, String> toJson() => {'role': role, 'content': content};
}

class ChatStore {
  static const _key = 'chat_history_v1';

  static Future<List<ChatMsg>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final out = <ChatMsg>[];
      for (final e in list) {
        if (e is Map &&
            (e['role'] == 'user' || e['role'] == 'assistant') &&
            e['content'] is String) {
          out.add(ChatMsg(e['role'] as String, e['content'] as String));
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<ChatMsg> msgs) async {
    try {
      final keep = msgs.where((m) => m.content.trim().isNotEmpty).toList();
      final tail = keep.length > 40 ? keep.sublist(keep.length - 40) : keep;
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(tail.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_key);
    } catch (_) {}
  }
}
