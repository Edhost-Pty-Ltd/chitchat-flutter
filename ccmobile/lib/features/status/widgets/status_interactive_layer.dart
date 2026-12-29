import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session.dart';
import '../../chats/screens/location_view_screen.dart';
import '../../safety/link_safety.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../domain/status_stickers.dart';
import 'status_sticker_views.dart';

/// My vote on a status (one per status).
final myStatusVoteProvider = StreamProvider.autoDispose.family<StatusPollVote?, String>((ref, statusId) {
  final me = ref.watch(currentUidProvider);
  if (me == null) return Stream.value(null);
  return ref.watch(statusRepositoryProvider).watchMyVote(statusId, me);
});

/// What I answered on a status's question sticker.
final myStatusAnswerProvider = StreamProvider.autoDispose.family<String?, String>((ref, statusId) {
  final me = ref.watch(currentUidProvider);
  if (me == null) return Stream.value(null);
  return ref.watch(statusRepositoryProvider).watchMyAnswer(statusId, me);
});

/// Where the picture is inside [area]: the whole area, or the largest
/// rectangle with [aspect] (width / height) centred in it (BoxFit.contain).
Rect statusPictureRect(Size area, double? aspect) {
  if (aspect == null || aspect <= 0 || area.isEmpty) return Offset.zero & area;
  final w = area.width / area.height > aspect ? area.height * aspect : area.width;
  final h = w / aspect;
  return Rect.fromLTWH((area.width - w) / 2, (area.height - h) / 2, w, h);
}

/// Poll, question, link and place stickers on a status, in the place the
/// owner put them. Viewers vote, answer, open links and places; the owner
/// sees live results and taps for the full Insights ([onInsights]).
class StatusInteractiveLayer extends ConsumerWidget {
  const StatusInteractiveLayer({
    super.key,
    required this.item,
    required this.isMine,
    this.archived = false,
    this.onPause,
    this.onInsights,
  });

  final StatusItem item;
  final bool isMine;
  final bool archived;

  /// Called with true while a sheet is open, so the status waits.
  final ValueChanged<bool>? onPause;
  final VoidCallback? onInsights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.interactives.isEmpty) return const SizedBox.shrink();
    final canAct = !isMine && !archived;
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      return Stack(children: [
        for (final s in item.interactives)
          () {
            final rect = statusPictureRect(size, s.aspect);
            return Positioned(
              left: rect.left + s.x * rect.width,
              top: rect.top + s.y * rect.height,
              child: Transform.rotate(
                angle: s.rotation,
                child: Transform.scale(
                  scale: (s.w * rect.width / kStickerBaseWidth).clamp(0.3, 4.0),
                  child: _one(context, ref, s, canAct),
                ),
              ),
            );
          }(),
      ]);
    });
  }

  Widget _one(BuildContext context, WidgetRef ref, StatusSticker s, bool canAct) {
    switch (s.kind) {
      case StatusStickerKind.poll:
        final vote = canAct ? ref.watch(myStatusVoteProvider(item.id)).value : null;
        var tally = item.tallyFor(s);
        if (vote != null && vote.stickerId == s.id && tally.counts[vote.option.clamp(0, tally.counts.length - 1)] == 0) {
          tally = tally.withVote(vote.option);
        }
        final voted = vote != null && vote.stickerId == s.id;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isMine ? onInsights : null,
          child: StatusStickerCard(
            sticker: s,
            tally: tally,
            myVote: voted ? vote.option : null,
            showResults: voted || isMine || archived,
            onVote: canAct && vote == null && !item.expired ? (i) => _vote(context, ref, s, i) : null,
          ),
        );
      case StatusStickerKind.question:
        final mine = canAct ? ref.watch(myStatusAnswerProvider(item.id)).value : null;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isMine ? onInsights : (canAct ? () => _answer(context, ref, s, mine) : null),
          child: StatusStickerCard(sticker: s, answered: mine != null),
        );
      case StatusStickerKind.link:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: s.url == null ? null : () => _openLink(context, ref, s, canAct),
          child: StatusStickerCard(sticker: s),
        );
      case StatusStickerKind.location:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: s.lat == null || s.lng == null ? null : () => _openPlace(context, s),
          child: StatusStickerCard(sticker: s),
        );
    }
  }

  Future<void> _vote(BuildContext context, WidgetRef ref, StatusSticker s, int option) async {
    try {
      final me = ref.read(meProvider);
      await ref.read(statusRepositoryProvider).vote(item.id, me.uid, me.bestName, s.id, option);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _answer(BuildContext context, WidgetRef ref, StatusSticker s, String? previous) async {
    onPause?.call(true);
    try {
      final text = await showAnswerSheet(context, s, previous: previous);
      if (text == null || !context.mounted) return;
      final me = ref.read(meProvider);
      await ref.read(statusRepositoryProvider).sendAnswer(item.id, me.uid, me.bestName, s.id, text);
      if (context.mounted) showSnack(context, 'Answer sent');
    } catch (e) {
      if (context.mounted) showError(context, e);
    } finally {
      onPause?.call(false);
    }
  }

  Future<void> _openLink(BuildContext context, WidgetRef ref, StatusSticker s, bool canAct) async {
    onPause?.call(true);
    try {
      if (canAct) {
        final me = ref.read(currentUidProvider);
        if (me != null) await ref.read(statusRepositoryProvider).recordLinkTap(item.id, me, s.id);
      }
      if (context.mounted) await openLinkSafely(context, s.url!, displayText: s.text);
    } finally {
      onPause?.call(false);
    }
  }

  Future<void> _openPlace(BuildContext context, StatusSticker s) async {
    onPause?.call(true);
    try {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => LocationViewScreen(lat: s.lat!, lng: s.lng!, name: s.text.isEmpty ? 'Location' : s.text, address: s.address),
      ));
    } finally {
      onPause?.call(false);
    }
  }
}
