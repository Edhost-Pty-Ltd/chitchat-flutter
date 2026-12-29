import 'dart:convert';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/local_prefs.dart';
import '../domain/chat_style.dart';

/// Bubble style for every chat plus per-chat overrides, kept on this phone.
@immutable
class ChatStyles {
  const ChatStyles({this.global = ChatStyle.standard, this.perChat = const {}});
  final ChatStyle global;
  final Map<String, ChatStyle> perChat;

  ChatStyle forChat(String chatId) => perChat[chatId] ?? global;
}

class ChatStyleController extends Notifier<ChatStyles> {
  static const _key = 'chat_style_v1';
  static const global = '*';

  @override
  ChatStyles build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const ChatStyles();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final per = (j['chats'] as Map?)?.map((k, v) => MapEntry(k as String, ChatStyle.fromJson(Map<String, dynamic>.from(v as Map)))) ?? {};
      return ChatStyles(
        global: j['global'] is Map ? ChatStyle.fromJson(Map<String, dynamic>.from(j['global'] as Map)) : ChatStyle.standard,
        perChat: per,
      );
    } catch (_) {
      return const ChatStyles();
    }
  }

  /// Saves [style] for [chatId], or for every chat when [chatId] is [global].
  Future<void> set(String chatId, ChatStyle style) async {
    state = chatId == global
        ? ChatStyles(global: style, perChat: state.perChat)
        : ChatStyles(global: state.global, perChat: {...state.perChat, chatId: style});
    await _save();
  }

  /// Drops one chat's override so it follows the global style again.
  Future<void> clearChat(String chatId) async {
    state = ChatStyles(global: state.global, perChat: {...state.perChat}..remove(chatId));
    await _save();
  }

  Future<void> _save() => ref.read(sharedPrefsProvider).setString(
        _key,
        jsonEncode({
          'global': state.global.toJson(),
          'chats': {for (final e in state.perChat.entries) e.key: e.value.toJson()},
        }),
      );
}

final chatStyleProvider = NotifierProvider<ChatStyleController, ChatStyles>(ChatStyleController.new);

/// The style for one chat (its own override, else the global one).
final chatStyleForProvider = Provider.family<ChatStyle, String>((ref, chatId) => ref.watch(chatStyleProvider.select((s) => s.forChat(chatId))));

/// Preset backgrounds (not photos), global or per chat, plus the dark-mode dim.
@immutable
class ChatBackgrounds {
  const ChatBackgrounds({this.global, this.perChat = const {}, this.dim = 0.25});
  final String? global;
  final Map<String, String> perChat;

  /// 0..0.7 black overlay in dark mode.
  final double dim;

  String? forChat(String chatId) => perChat[chatId] ?? global;
}

class ChatBackgroundController extends Notifier<ChatBackgrounds> {
  static const _key = 'chat_bg_v1';
  static const global = '*';

  @override
  ChatBackgrounds build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw == null) return const ChatBackgrounds();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return ChatBackgrounds(
        global: j['global'] as String?,
        perChat: Map<String, String>.from((j['chats'] as Map?) ?? {}),
        dim: ((j['dim'] as num?)?.toDouble() ?? 0.25).clamp(0.0, 0.7),
      );
    } catch (_) {
      return const ChatBackgrounds();
    }
  }

  Future<void> set(String chatId, String presetId) async {
    state = chatId == global
        ? ChatBackgrounds(global: presetId, perChat: state.perChat, dim: state.dim)
        : ChatBackgrounds(global: state.global, perChat: {...state.perChat, chatId: presetId}, dim: state.dim);
    await _save();
  }

  Future<void> clear(String chatId) async {
    if (chatId == global ? state.global == null : !state.perChat.containsKey(chatId)) return;
    state = chatId == global
        ? ChatBackgrounds(perChat: state.perChat, dim: state.dim)
        : ChatBackgrounds(global: state.global, perChat: {...state.perChat}..remove(chatId), dim: state.dim);
    await _save();
  }

  Future<void> setDim(double v) async {
    state = ChatBackgrounds(global: state.global, perChat: state.perChat, dim: v.clamp(0.0, 0.7));
    await _save();
  }

  Future<void> _save() => ref.read(sharedPrefsProvider).setString(
        _key,
        jsonEncode({'global': state.global, 'chats': state.perChat, 'dim': state.dim}),
      );
}

final chatBackgroundProvider = NotifierProvider<ChatBackgroundController, ChatBackgrounds>(ChatBackgroundController.new);
