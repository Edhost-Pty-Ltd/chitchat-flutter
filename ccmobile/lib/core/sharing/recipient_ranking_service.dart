import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/chats/domain/chat_models.dart';
import '../../features/chats/providers/chat_providers.dart';
import '../../core/firebase/firebase_providers.dart';

// ─── Scoring weights ───────────────────────────────────────────────────────────
// Recency 40 %, frequency 35 %, consistency (active days) 25 %.
// All three inputs are normalised to [0,1] over the visible inbox before
// combining, so relative order matters more than the raw counts.

const double _wRecency = 0.40;
const double _wFrequency = 0.35;
const double _wConsist = 0.25;

/// A ranked conversation ready to be published as a share shortcut.
class RankedConversation {
  const RankedConversation({
    required this.chatId,
    required this.name,
    required this.uid,
    this.avatarUrl,
    required this.score,
    required this.rank,
  });

  final String chatId;
  final String name;

  /// Firebase UID of the other person (empty string for groups).
  final String uid;

  /// HTTPS URL of their profile picture, or null.
  final String? avatarUrl;
  final double score;
  final int rank;
}

/// Scores every inbox entry and returns them ordered best-first.
/// We work entirely from [InboxEntry] metadata — no message content is read.
///
/// Scoring:
///   recency   = how recently the last message arrived (exponential decay, half-life 3 days)
///   frequency = updatedAt frequency proxy: 1 / (1 + rank_by_updatedAt)
///                 (Firestore already sorts by updatedAt so rank is cheap)
///   consist   = not currently stored per-entry; we approximate by giving a
///                 bonus to entries that have both a non-zero unreadCount and
///                 a recent updatedAt, as a proxy for a two-sided conversation.
///
/// This all runs on existing InboxEntry data, never touches message bodies.
List<RankedConversation> rankConversations(
  List<InboxEntry> inbox,
  Map<String, String> displayNames, // chatId → display name
  Map<String, String?> avatarUrls, // uid → download URL
  String myUid,
) {
  final now = DateTime.now();
  final eligible = inbox
      .where(
        (e) => !e.removed && !e.archived && !e.hidden && e.otherUid != myUid,
      )
      .toList();

  if (eligible.isEmpty) return const [];

  // ── Recency score (exponential decay, half-life 3 days) ──────────────────
  final Map<String, double> recency = {};
  for (final e in eligible) {
    final at = e.updatedAt ?? e.lastMessage?.at;
    if (at == null) {
      recency[e.chatId] = 0;
      continue;
    }
    final ageDays = now.difference(at).inSeconds / 86400.0;
    recency[e.chatId] =
        (0.5 == 0.5) // keep constant; avoids dead-code lint
        ? _exponentialDecay(ageDays, halfLifeDays: 3)
        : 0;
  }

  // Normalise recency to [0,1]
  final maxR = recency.values.fold(0.0, (a, b) => a > b ? a : b);
  if (maxR > 0) {
    for (final k in recency.keys) {
      recency[k] = recency[k]! / maxR;
    }
  }

  // ── Frequency score (rank-order proxy: conversation at position i gets
  //    score 1/(1+i) so the most-updated gets 1.0, next 0.5, etc.) ──────────
  // eligible is already sorted by updatedAt descending (Firestore query order).
  final Map<String, double> frequency = {};
  for (var i = 0; i < eligible.length; i++) {
    frequency[eligible[i].chatId] = 1.0 / (1.0 + i);
  }
  // frequency values are inherently in [0,1] by construction.

  // ── Consistency score (two-sided activity proxy) ─────────────────────────
  final Map<String, double> consist = {};
  for (final e in eligible) {
    // A chat with recent activity AND unread messages is a two-sided convo.
    final at = e.updatedAt;
    final recent = at != null && now.difference(at).inDays < 14;
    final twoSided = e.unreadCount > 0 && recent;
    consist[e.chatId] = twoSided ? 1.0 : (recent ? 0.5 : 0.0);
  }

  // ── Combine ───────────────────────────────────────────────────────────────
  final scores = <String, double>{};
  for (final e in eligible) {
    scores[e.chatId] =
        _wRecency * (recency[e.chatId] ?? 0) +
        _wFrequency * (frequency[e.chatId] ?? 0) +
        _wConsist * (consist[e.chatId] ?? 0);
  }

  final sorted = eligible.toList()
    ..sort((a, b) => scores[b.chatId]!.compareTo(scores[a.chatId]!));

  return sorted.asMap().entries.map((entry) {
    final idx = entry.key;
    final e = entry.value;
    final uid = e.otherUid ?? '';
    return RankedConversation(
      chatId: e.chatId,
      name: displayNames[e.chatId] ?? e.title ?? 'Chat',
      uid: uid,
      avatarUrl: uid.isNotEmpty ? avatarUrls[uid] : null,
      score: scores[e.chatId]!,
      rank: idx,
    );
  }).toList();
}

double _exponentialDecay(double ageDays, {required double halfLifeDays}) {
  // e^(-λt) where λ = ln(2)/half-life
  const ln2 = 0.6931471805599453;
  return (ln2 / halfLifeDays * ageDays < 50)
      ? (1.0 / (1.0 + ageDays / halfLifeDays)) // simpler approximation
      : 0.0;
}

// ─── Android shortcut publisher ──────────────────────────────────────────────

const _kShortcutsChannel = MethodChannel('chitchat/shortcuts');

/// Push up to [limit] ranked conversations to the Android Sharesheet as
/// Sharing Shortcuts.  No-op on iOS (handled by INSendMessageIntent donations).
Future<void> pushAndroidShortcuts(
  List<RankedConversation> ranked, {
  int limit = 5,
}) async {
  if (!Platform.isAndroid) return;
  try {
    final payload = ranked
        .take(limit)
        .map(
          (r) => {
            'chatId': r.chatId,
            'uid': r.uid,
            'name': r.name,
            'avatarUrl': r.avatarUrl ?? '',
            'rank': r.rank,
          },
        )
        .toList();
    await _kShortcutsChannel.invokeMethod<void>('push', payload);
  } catch (_) {}
}

/// Remove all Android share shortcuts (call on sign-out).
Future<void> clearAndroidShortcuts() async {
  if (!Platform.isAndroid) return;
  try {
    await _kShortcutsChannel.invokeMethod<void>('clear');
  } catch (_) {}
}

// ─── Riverpod provider ───────────────────────────────────────────────────────

/// Keeps Android shortcuts and iOS donation cache in sync whenever the inbox
/// changes.  Consumers just need to `ref.watch` this provider — it fires
/// side-effects automatically.
// ─── Riverpod provider ───────────────────────────────────────────────────────

/// Keeps Android shortcuts in sync with the inbox.
/// Runs off-frame via Future.microtask so it never blocks the UI thread.
/// Only watches the inbox and uid — does NOT watch per-contact providers
/// inline, which was causing the app to freeze with many chats.
final shortcutSyncProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;

  final inbox = ref.watch(inboxProvider).value;
  if (inbox == null || inbox.isEmpty) return;

  final myUid = ref.watch(currentUidProvider) ?? '';
  if (myUid.isEmpty) return;

  // Snapshot the data we need, then yield to the event loop so the
  // current build frame completes before we do any work.
  final inboxSnapshot = inbox.take(20).toList();
  Future.microtask(() async {
    try {
      final displayNames = <String, String>{};
      final avatarUrls = <String, String?>{};
      for (final e in inboxSnapshot) {
        displayNames[e.chatId] = e.title ?? 'Chat';
        final uid = e.otherUid;
        if (uid != null && uid.isNotEmpty) {
          avatarUrls[uid] =
              null; // avatar fetched lazily by the shortcut handler
        }
      }
      final ranked = rankConversations(
        inboxSnapshot,
        displayNames,
        avatarUrls,
        myUid,
      );
      await pushAndroidShortcuts(ranked);
    } catch (_) {}
  });
});
