import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/profile_photo_viewer.dart';
import '../data/status_repository.dart';
import '../screens/status_viewer_screen.dart';

/// Ring colour for unseen status updates.
const kUnseenStatusBlue = Color(0xFF1A8CFF);

/// Ring colour for updates the person shared with their Close friends.
const kCloseFriendsRing = Color(0xFF22C55E);

/// True while [uid] has status updates I have not watched yet.
final hasUnseenStatusProvider = Provider.family<bool, String>((ref, uid) {
  final feed = ref.watch(statusFeedProvider).value;
  return feed?.recent.any((g) => g.ownerId == uid) ?? false;
});

/// True while the unseen updates of [uid] include one for Close friends.
final hasUnseenCloseFriendsProvider = Provider.family<bool, String>((ref, uid) {
  final feed = ref.watch(statusFeedProvider).value;
  final viewed = ref.watch(viewedStatusesProvider);
  final group = feed?.recent.where((g) => g.ownerId == uid).firstOrNull;
  return group?.items.any((s) => s.closeFriends && !viewed.contains(s.id)) ?? false;
});

/// An avatar that knows about status updates (WhatsApp): a blue ring while
/// the person has statuses I have not seen. Tapping it plays those statuses;
/// otherwise it opens the photo full screen (drag down to close).
///
/// [uid] is null for groups: no ring, tap shows the group photo.
class StatusAvatar extends ConsumerWidget {
  const StatusAvatar({
    super.key,
    required this.uid,
    required this.name,
    required this.photoPath,
    this.size = 48,
    this.isGroup = false,
    this.online = false,
    this.heroTag,
  });

  final String? uid;
  final String name;
  final String? photoPath;
  final double size;
  final bool isGroup;
  final bool online;
  final Object? heroTag;

  /// Ring thickness and the gap between ring and photo.
  static const _ring = 2.4;
  static const _gap = 2.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unseen = uid != null && ref.watch(hasUnseenStatusProvider(uid!));
    final close = unseen && ref.watch(hasUnseenCloseFriendsProvider(uid!));
    final inner = unseen ? size - 2 * (_ring + _gap) : size;
    return Semantics(
      button: true,
      label: unseen ? 'View $name\'s status' : 'View $name\'s photo',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unseen ? _openStatus(context) : showProfilePhoto(context, photoPath: photoPath, name: name, heroTag: heroTag),
        child: SizedBox(
          width: size,
          height: size,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.all(unseen ? _gap : 0),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: unseen ? Border.all(color: close ? kCloseFriendsRing : kUnseenStatusBlue, width: _ring) : null,
            ),
            child: Center(
              child: Avatar(name: name, photoPath: photoPath, size: inner, isGroup: isGroup, online: online, heroTag: heroTag),
            ),
          ),
        ),
      ),
    );
  }

  void _openStatus(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => StatusViewerScreen(ownerUid: uid!, queue: [uid!]),
        ),
      );
}
