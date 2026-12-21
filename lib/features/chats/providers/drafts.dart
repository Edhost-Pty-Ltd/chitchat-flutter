import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_prefs.dart';

/// Text typed in a chat but not sent (WhatsApp drafts), kept on this phone.
/// The composer restores it when the chat opens again; the chat list shows
/// "Draft: ..." for it.
class Drafts extends Notifier<Map<String, String>> {
  static const _prefix = 'draft:';

  @override
  Map<String, String> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return {
      for (final k in prefs.getKeys())
        if (k.startsWith(_prefix) && (prefs.getString(k) ?? '').trim().isNotEmpty)
          k.substring(_prefix.length): prefs.getString(k)!,
    };
  }

  void save(String chatId, String text) {
    final prefs = ref.read(sharedPrefsProvider);
    if (text.trim().isEmpty) {
      clear(chatId);
      return;
    }
    if (state[chatId] == text) return;
    prefs.setString('$_prefix$chatId', text);
    state = {...state, chatId: text};
  }

  void clear(String chatId) {
    if (!state.containsKey(chatId)) return;
    ref.read(sharedPrefsProvider).remove('$_prefix$chatId');
    state = {...state}..remove(chatId);
  }
}

final draftsProvider = NotifierProvider<Drafts, Map<String, String>>(Drafts.new);

/// The draft for one chat, if any.
final chatDraftProvider = Provider.family<String?, String>((ref, chatId) => ref.watch(draftsProvider.select((d) => d[chatId])));
