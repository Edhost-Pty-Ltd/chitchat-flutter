import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/storage/local_prefs.dart';
import '../../personalisation/providers/personalisation_providers.dart';

/// A photo as the chat background (WhatsApp "Set as wallpaper"), kept on
/// this phone: for one chat, or for every chat ([all]).
class ChatWallpapers extends Notifier<Map<String, String>> {
  static const all = '*';
  static const _prefix = 'wallpaper:';

  @override
  Map<String, String> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return {
      for (final k in prefs.getKeys())
        if (k.startsWith(_prefix) && File(prefs.getString(k) ?? '').existsSync()) k.substring(_prefix.length): prefs.getString(k)!,
    };
  }

  /// Copies [source] into the app's files and uses it for [chatId] (or all).
  Future<void> set(String chatId, File source) async {
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/wallpapers');
    await dir.create(recursive: true);
    final name = chatId == all ? 'all' : chatId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = await source.copy('${dir.path}/${name}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    final old = state[chatId];
    await ref.read(sharedPrefsProvider).setString('$_prefix$chatId', file.path);
    state = {...state, chatId: file.path};
    // One background per scope: a photo replaces any preset for it.
    await ref.read(chatBackgroundProvider.notifier).clear(chatId == all ? ChatBackgroundController.global : chatId);
    if (old != null && old != file.path) File(old).delete().ignore();
  }

  Future<void> reset(String chatId) async {
    final old = state[chatId];
    await ref.read(sharedPrefsProvider).remove('$_prefix$chatId');
    state = {...state}..remove(chatId);
    if (old != null) File(old).delete().ignore();
  }
}

final chatWallpapersProvider = NotifierProvider<ChatWallpapers, Map<String, String>>(ChatWallpapers.new);

/// The photo behind this chat: its own, else the one for all chats.
final chatWallpaperProvider = Provider.family<File?, String>((ref, chatId) {
  final w = ref.watch(chatWallpapersProvider);
  final path = w[chatId] ?? w[ChatWallpapers.all];
  return path == null ? null : File(path);
});
