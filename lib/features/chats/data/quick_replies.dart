import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/local_prefs.dart';

/// Saved reply (business "Quick replies"): a short title and the text sent
/// when it is picked from the composer's "+" menu.
class QuickReply {
  const QuickReply({required this.id, required this.title, required this.text});
  final String id;
  final String title;
  final String text;

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'text': text};
  factory QuickReply.fromJson(Map<String, dynamic> j) => QuickReply(
    id: j['id'] as String? ?? '',
    title: j['title'] as String? ?? '',
    text: j['text'] as String? ?? '',
  );
}

/// Locally stored quick replies (each phone keeps its own set; they are a
/// typing aid, not shared account data).
class QuickReplies extends Notifier<List<QuickReply>> {
  static const _key = 'quick_replies_v1';

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  List<QuickReply> build() {
    final raw = _prefs.getString(_key);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => QuickReply.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save() async {
    await _prefs.setString(
      _key,
      jsonEncode([for (final q in state) q.toJson()]),
    );
  }

  Future<void> add(String title, String text) async {
    final t = title.trim();
    final body = text.trim();
    if (t.isEmpty || body.isEmpty) return;
    state = [
      ...state,
      QuickReply(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: t,
        text: body,
      ),
    ];
    await _save();
  }

  Future<void> update(QuickReply reply, {required String title, required String text}) async {
    state = [
      for (final q in state)
        q.id == reply.id ? QuickReply(id: q.id, title: title.trim(), text: text.trim()) : q,
    ];
    await _save();
  }

  Future<void> remove(QuickReply reply) async {
    state = state.where((q) => q.id != reply.id).toList();
    await _save();
  }
}

final quickRepliesProvider =
    NotifierProvider<QuickReplies, List<QuickReply>>(QuickReplies.new);

/// Starter set for a business account's first run.
const kDefaultQuickReplies = <({String title, String text})>[
  (title: 'Greeting', text: 'Hi! Thanks for reaching out. How can we help you today?'),
  (title: 'On my way', text: 'Thank you for your order. We are on our way to you now.'),
  (title: 'Hours', text: 'We are open Monday to Friday, 08:00 to 17:00.'),
];
