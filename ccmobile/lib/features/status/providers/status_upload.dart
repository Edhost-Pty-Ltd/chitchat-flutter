import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session.dart';
import '../../profile/data/profile_repository.dart';
import '../../contacts/data/contacts_repository.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../widgets/schedule_sheet.dart';

/// One status on its way to the server. The editor closes as soon as Send is
/// tapped; this keeps uploading while the user carries on in the app.
@immutable
class StatusUpload {
  const StatusUpload({
    required this.id,
    required this.type,
    this.progress = 0,
    this.failed = false,
    this.error,
    this.count = 1,
  });

  final String id;
  final StatusType type;

  /// Items in this upload (several when posted together).
  final int count;
  final double progress;
  final bool failed;
  final String? error;

  String get label => count > 1
      ? '$count status updates'
      : switch (type) {
          StatusType.text => 'Text status',
          StatusType.image => 'Photo',
          StatusType.video => 'Video',
          StatusType.voice => 'Voice status',
        };

  IconData get icon => switch (type) {
    StatusType.text => Icons.text_fields_rounded,
    StatusType.image => Icons.photo_outlined,
    StatusType.video => Icons.videocam_outlined,
    StatusType.voice => Icons.mic_none_rounded,
  };

  StatusUpload copyWith({double? progress, bool? failed, String? error}) =>
      StatusUpload(
        id: id,
        type: type,
        count: count,
        progress: progress ?? this.progress,
        failed: failed ?? this.failed,
        error: error,
      );
}

/// One item of a post from the editor: the file (photo edits already
/// burned in), an optional video cut [trimStart]..[trimEnd], the video's
/// drawing/text [overlay], sound, and @mentions.
typedef StatusBatchItem = ({
  File file,
  bool isVideo,
  String? caption,
  int? durationMs,
  Duration? trimStart,
  Duration? trimEnd,
  File? overlay,
  bool muted,
  List<StatusMention> mentions,
  // Interactive stickers and background audio of this item.
  StatusExtras extras,
});

/// Who sees a status: the viewer list and the privacy it came from.
typedef StatusAudience = ({List<String> viewers, PrivacySettings privacy});

/// A job returns the new status id and whether anyone can see it.
typedef _Job =
    Future<({String id, bool seen, DateTime? scheduledFor})> Function(
      void Function(double) onProgress,
    );

/// Background status uploads with app-wide toasts: "Uploading…", then
/// "Status uploaded · View", or "Couldn't post · Retry".
class StatusUploads extends Notifier<List<StatusUpload>> {
  final _jobs = <String, _Job>{};

  @override
  List<StatusUpload> build() => const [];

  String get _uid => ref.read(currentUidProvider)!;

  /// Work out the audience in the background (never blocks the editor).
  /// Uses what is already loaded, waits a few seconds otherwise, and falls
  /// back to the contacts cached on this phone.
  Future<StatusAudience> _audience({bool closeFriends = false}) async {
    final privacy =
        ref.read(mySettingsProvider).value?.privacy ??
        (await ref
                .read(mySettingsProvider.future)
                .timeout(
                  const Duration(seconds: 8),
                  onTimeout: () => (
                    privacy: const PrivacySettings(),
                    notifications: const NotificationPrefs(),
                  ),
                ))
            .privacy;
    // Close friends: my own list (users/{me}/private/closeFriends), not a
    // status privacy list; the rules check the viewers against it.
    final friends = closeFriends ? await _repo.closeFriends(_uid) : null;
    final contacts =
        ref.read(contactsProvider).value ??
        await ref
            .read(contactsProvider.future)
            .timeout(
              const Duration(seconds: 4),
              onTimeout: () => ContactsSnapshot(
                permission: ContactsPermission.granted,
                contacts: ref.read(contactsRepositoryProvider).cached(),
              ),
            );
    final viewers = _repo.audienceFor(
      privacy,
      contacts.onApp.map((c) => c.uid!).toList(),
      ref.read(blockedIdsProvider),
      closeFriends: friends,
    );
    return (viewers: viewers, privacy: privacy);
  }

  String get _name => ref.read(meProvider).bestName;
  StatusRepository get _repo => ref.read(statusRepositoryProvider);

  /// [resharedFrom]: the status this reshares (its owner is told).
  void postText({
    required String text,
    required int backgroundColor,
    required int textColor,
    String? resharedFrom,
    StatusExtras extras = const StatusExtras(),
  }) => _start(StatusType.text, (_) async {
    final a = await _audience(closeFriends: extras.closeFriends);
    final id = await _repo.postText(
      _uid,
      ownerName: _name,
      text: text,
      backgroundColor: backgroundColor,
      textColor: textColor,
      viewers: a.viewers,
      privacy: a.privacy,
      resharedFrom: resharedFrom,
      extras: extras,
    );
    return (id: id, seen: a.viewers.isNotEmpty, scheduledFor: extras.publishAt);
  });

  /// [prepare] runs in the background before the upload (video trim), so
  /// the editor can close at once.
  /// [prepare] runs in the background before the upload (video trim), so
  /// the editor can close at once.
  void postMedia({
    required File file,
    Future<File> Function()? prepare,
    required bool isVideo,
    String? caption,
    int? durationMs,
    File? overlay,
    bool muted = false,
    List<StatusMention> mentions = const [],
    bool closeFriends = false,
  }) =>
      _start(isVideo ? StatusType.video : StatusType.image, (onProgress) async {
        final a = await _audience(closeFriends: closeFriends);
        final source = prepare == null ? file : await prepare();
        final id = await _repo.postMedia(
          _uid,
          ownerName: _name,
          file: source,
          isVideo: isVideo,
          caption: caption,
          durationMs: durationMs,
          overlay: overlay,
          muted: muted,
          mentions: mentions,
          viewers: a.viewers,
          privacy: a.privacy,
          onProgress: onProgress,
        );
        return (
          id: id,
          seen: a.viewers.isNotEmpty || mentions.isNotEmpty,
          scheduledFor: null,
        );
      });

  void postVoice({
    required File file,
    required int durationMs,
    required int backgroundColor,
    String? resharedFrom,
  }) => _start(StatusType.voice, (onProgress) async {
    final a = await _audience();
    final id = await _repo.postVoice(
      _uid,
      ownerName: _name,
      file: file,
      durationMs: durationMs,
      backgroundColor: backgroundColor,
      viewers: a.viewers,
      privacy: a.privacy,
      onProgress: onProgress,
      resharedFrom: resharedFrom,
    );
    return (id: id, seen: a.viewers.isNotEmpty, scheduledFor: null);
  });

  /// Everything from one Send: a single upload entry and one toast, posted
  /// in order. Each item becomes its own status.
  /// [resharedFrom]: the first item reshares that status.
  void postMediaBatch(
    List<StatusBatchItem> items, {
    bool closeFriends = false,
    DateTime? publishAt,
    String? resharedFrom,
  }) {
    debugPrint('[StatusUploads] postMediaBatch called with ${items.length} items');
    if (items.isEmpty) return;
    final type = items.first.isVideo ? StatusType.video : StatusType.image;
    _start(type, count: items.length, (onProgress) async {
      debugPrint('[StatusUploads] Starting batch upload job');
      final a = await _audience(closeFriends: closeFriends);
      debugPrint('[StatusUploads] Audience: ${a.viewers.length} viewers');
      String? firstId;
      final n = items.length;
      for (var i = 0; i < n; i++) {
        debugPrint('[StatusUploads] Processing item $i of $n');
        final item = items[i];
        var file = item.file;
        if (item.isVideo && item.trimEnd != null) {
          debugPrint('[StatusUploads] Trimming video...');
          file = await VideoEdit.trim(
            file.path,
            item.trimStart ?? Duration.zero,
            item.trimEnd!,
          );
        }
        debugPrint('[StatusUploads] Calling postMedia for item $i');
        final id = await _repo.postMedia(
          _uid,
          ownerName: _name,
          file: file,
          isVideo: item.isVideo,
          caption: item.caption,
          durationMs: item.durationMs,
          overlay: item.overlay,
          muted: item.muted,
          mentions: item.mentions,
          viewers: a.viewers,
          privacy: a.privacy,
          onProgress: (p) {
            debugPrint(
              '[StatusUploads] Item $i progress: ${(p * 100).toStringAsFixed(1)}%',
            );
            onProgress((i + p) / n);
          },
          resharedFrom: i == 0 ? resharedFrom : null,
          extras: StatusExtras(
            closeFriends: closeFriends,
            publishAt: publishAt,
            stickers: item.extras.stickers,
            audio: item.extras.audio,
            audioName: item.extras.audioName,
            audioStartMs: item.extras.audioStartMs,
            audioMs: item.extras.audioMs,
          ),
        );
        debugPrint('[StatusUploads] Item $i complete with ID: $id');
        firstId ??= id;
        onProgress((i + 1) / n);
      }
      debugPrint('[StatusUploads] All items uploaded, first ID: $firstId');
      return (
        id: firstId!,
        seen: a.viewers.isNotEmpty || items.any((i) => i.mentions.isNotEmpty),
        scheduledFor: publishAt,
      );
    });
  }

  void retry(String id) {
    final job = _jobs[id];
    if (job == null) return;
    _update(id, (u) => u.copyWith(failed: false, progress: 0));
    unawaited(_run(id, job));
  }

  void discard(String id) {
    _jobs.remove(id);
    state = [
      for (final u in state)
        if (u.id != id) u,
    ];
  }

  void _start(StatusType type, _Job job, {int count = 1}) {
    final id = const Uuid().v4();
    _jobs[id] = job;
    state = [...state, StatusUpload(id: id, type: type, count: count)];
    _toast(
      type == StatusType.text
          ? 'Posting status…'
          : (count > 1
                ? 'Uploading $count status updates…'
                : 'Uploading status…'),
      icon: Icons.cloud_upload_outlined,
    );
    unawaited(_run(id, job));
  }

  Future<void> _run(String id, _Job job) async {
    var lastPct = -1;
    try {
      final result = await job((p) {
        // Rebuild at most once per percent.
        final pct = (p * 100).floor();
        if (pct == lastPct) return;
        lastPct = pct;
        _update(id, (u) => u.copyWith(progress: p));
      });
      _jobs.remove(id);
      state = [
        for (final u in state)
          if (u.id != id) u,
      ];
      final statusId = result.id;
      final at = result.scheduledFor;
      if (at != null) {
        _toast(
          'Scheduled for ${scheduleLabel(at)}',
          icon: Icons.schedule_rounded,
        );
        return;
      }
      _toast(
        result.seen
            ? 'Status uploaded'
            : 'Status posted, but none of your contacts are in its audience',
        icon: result.seen
            ? Icons.check_circle_rounded
            : Icons.info_outline_rounded,
        action: SnackBarAction(
          label: 'View',
          onPressed: () => ref
              .read(goRouterProvider)
              .push(
                Uri(
                  path: Routes.statusViewer(_uid),
                  queryParameters: {'start': statusId},
                ).toString(),
              ),
        ),
      );
    } catch (e, st) {
      debugPrint('[StatusUploads] _run FAILED: $e\n$st');
      final message = AppException.from(e).message;
      _update(id, (u) => u.copyWith(failed: true, error: message));
      _toast(
        "Couldn't post your status: $message",
        icon: Icons.error_outline_rounded,
        error: true,
        action: SnackBarAction(label: 'Retry', onPressed: () => retry(id)),
      );
    }
  }

  void _update(String id, StatusUpload Function(StatusUpload) f) {
    state = [for (final u in state) u.id == id ? f(u) : u];
  }

  void _toast(
    String text, {
    required IconData icon,
    bool error = false,
    SnackBarAction? action,
  }) {
    final messenger = rootMessengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          // Gone after 3 s, also with a "View" / "Retry" button: a snack bar
          // with an action otherwise stays until it is tapped.
          duration: Duration(seconds: error ? 5 : 3),
          persist: false,
          content: Row(
            children: [
              Icon(
                icon,
                color: error
                    ? const Color(0xFFFF8A80)
                    : const Color(0xFF7CE38B),
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text)),
            ],
          ),
          action: action,
        ),
      );
  }
}

final statusUploadsProvider =
    NotifierProvider<StatusUploads, List<StatusUpload>>(StatusUploads.new);
