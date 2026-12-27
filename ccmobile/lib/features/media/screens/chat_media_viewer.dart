import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind, VelocityTracker;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/desktop_files.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/media_thumbnail.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_wallpaper_store.dart';
import '../../chats/screens/forward_screen.dart';
import '../../chats/widgets/composer.dart' show composerProvider;
import '../../chats/widgets/report_sheet.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../../status/screens/status_composer_screen.dart';
import '../widgets/storage_image.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/storage/chat_media_cache.dart';

/// "Name" for a message's sender ("You" for mine).
String _sender(WidgetRef ref, ChatMessage m) =>
    m.senderId == ref.read(currentUidProvider) ? 'You' : ref.read(displayNameProvider(m.senderId));

String _when(ChatMessage m) => DateFormat('yyyy/MM/dd, HH:mm').format(m.createdAt ?? DateTime.now());

/// What can be done with a chat photo or video (WhatsApp's viewer and its
/// share sheet). Each downloads the file once (MediaService.download).
abstract final class ChatMediaActions {
  static Future<File?> _file(BuildContext context, WidgetRef ref, ChatMessage m) async {
    final path = m.media?.path;
    if (path == null) return null;
    return runWithProgress(context, () => ref.read(mediaServiceProvider).download(path, fileName: m.media?.fileName), label: 'Preparing...');
  }

  static Future<void> save(BuildContext context, WidgetRef ref, List<ChatMessage> items) async {
    // Windows / Linux: no photo library plugin; save into Downloads/ChitChat.
    if (DesktopFiles.savesToDownloads) {
      final saved = await runWithProgress<int>(context, () async {
        var n = 0;
        for (final m in items) {
          final path = m.media?.path;
          if (path == null) continue;
          final f = await ref.read(mediaServiceProvider).download(path, fileName: m.media?.fileName);
          await DesktopFiles.saveToDownloads(f, name: m.media?.fileName);
          n++;
        }
        return n;
      }, label: items.length > 1 ? 'Saving ${items.length} items...' : 'Saving...');
      if (saved != null && context.mounted) showSnack(context, saved == 1 ? 'Saved to Downloads › ChitChat' : 'Saved $saved items to Downloads › ChitChat');
      return;
    }
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.hasAccess && perm != PermissionState.limited) {
      if (context.mounted) showSnack(context, 'Allow ChitChat to add photos in Settings to save them.', error: true);
      return;
    }
    if (!context.mounted) return;
    final saved = await runWithProgress<int>(context, () async {
      var n = 0;
      for (final m in items) {
        final path = m.media?.path;
        if (path == null) continue;
        final f = await ref.read(mediaServiceProvider).download(path, fileName: m.media?.fileName);
        final name = f.path.split('/').last;
        if (m.type == MessageType.video) {
          await PhotoManager.editor.saveVideo(f, title: name);
        } else {
          await PhotoManager.editor.saveImageWithPath(f.path, title: name);
        }
        n++;
      }
      return n;
    }, label: items.length > 1 ? 'Saving ${items.length} items...' : 'Saving...');
    if (saved != null && context.mounted) showSnack(context, saved == 1 ? 'Saved to Photos' : 'Saved $saved items to Photos');
  }

  static Future<void> share(BuildContext context, WidgetRef ref, ChatMessage m) async {
    final f = await _file(context, ref, m);
    if (f == null) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: m.text));
  }

  static Future<void> forward(BuildContext context, WidgetRef ref, List<ChatMessage> items, String chatId) async {
    final targets = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => ForwardScreen(excludeChatId: chatId)),
    );
    if (targets == null || targets.isEmpty || !context.mounted) return;
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    final n = await runWithProgress(context, () async {
      var count = 0;
      for (final m in items) {
        count = await repo.forward(m, uid, targets);
      }
      return count;
    }, label: 'Forwarding...');
    if (n != null && context.mounted) showSnack(context, 'Forwarded to $n ${n == 1 ? 'chat' : 'chats'}');
  }

  static Future<void> addToStatus(BuildContext context, WidgetRef ref, ChatMessage m) async {
    final f = await _file(context, ref, m);
    if (f == null || !context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => StatusMediaComposer(file: f, isVideo: m.type == MessageType.video, initialCaption: m.text),
    ));
  }

  static Future<void> setProfilePhoto(BuildContext context, WidgetRef ref, ChatMessage m) async {
    final f = await _file(context, ref, m);
    final uid = ref.read(currentUidProvider);
    if (f == null || uid == null || !context.mounted) return;
    final ok = await runWithProgress(context, () async {
      final media = ref.read(mediaServiceProvider);
      final small = await media.compressImage(f, maxEdge: 1080);
      final up = await media.upload(small, folder: 'avatars/$uid', maxBytes: MediaLimits.avatarBytes);
      await ref.read(profileRepositoryProvider).updateProfile(uid, photoPath: up.path);
      return true;
    }, label: 'Updating photo...');
    if (ok == true && context.mounted) showSnack(context, 'Profile photo updated');
  }

  /// Google Lens on the photo's link (the link only works for this file).
  static Future<void> searchWeb(BuildContext context, WidgetRef ref, ChatMessage m) async {
    final path = m.media?.thumbPath ?? m.media?.path;
    if (path == null) return;
    final url = await ref.read(mediaServiceProvider).url(path);
    await launchUrl(
      Uri.parse('https://lens.google.com/uploadbyurl?url=${Uri.encodeComponent(url)}'),
      mode: LaunchMode.externalApplication,
    );
  }

  static Future<void> setWallpaper(BuildContext context, WidgetRef ref, ChatMessage m, String chatId) async {
    final current = ref.read(chatWallpapersProvider);
    final where = await showChoiceSheet<String>(
      context,
      title: 'Set as wallpaper',
      choices: [
        const Choice('chat', 'This chat', icon: Ionicons.chatbubbleOutline),
        const Choice('all', 'All chats', icon: Ionicons.chatbubblesOutline),
        if (current.containsKey(chatId) || current.containsKey(ChatWallpapers.all))
          const Choice('reset', 'Back to the default wallpaper', icon: Ionicons.refreshOutline),
      ],
    );
    if (where == null || !context.mounted) return;
    final store = ref.read(chatWallpapersProvider.notifier);
    if (where == 'reset') {
      await store.reset(chatId);
      await store.reset(ChatWallpapers.all);
      if (context.mounted) showSnack(context, 'Wallpaper reset');
      return;
    }
    final f = await _file(context, ref, m);
    if (f == null) return;
    await store.set(where == 'all' ? ChatWallpapers.all : chatId, f);
    if (context.mounted) showSnack(context, 'Wallpaper set');
  }

  static Future<bool> delete(BuildContext context, WidgetRef ref, List<ChatMessage> items) async {
    final uid = ref.read(currentUidProvider)!;
    final allMine = items.every((m) => m.senderId == uid && !m.pending);
    final choice = await showChoiceSheet<String>(
      context,
      title: items.length > 1 ? 'Delete ${items.length} items?' : 'Delete this?',
      choices: [
        const Choice('me', 'Delete for me', icon: Ionicons.trashOutline, destructive: true),
        if (allMine) const Choice('everyone', 'Delete for everyone', icon: Ionicons.trash, destructive: true),
      ],
    );
    if (choice == null || !context.mounted) return false;
    final repo = ref.read(chatRepositoryProvider);
    try {
      for (final m in items) {
        if (choice == 'me') await repo.deleteForMe(m.chatId, m.id, uid);
        if (choice == 'everyone') await repo.deleteForEveryone(m);
      }
      return true;
    } catch (e) {
      if (context.mounted) showError(context, e);
      return false;
    }
  }

  /// The share button's sheet (WhatsApp): Save · Share · Forward, then the rest.
  static Future<void> moreSheet(BuildContext context, WidgetRef ref, ChatMessage m, String chatId) async {
    final mine = m.senderId == ref.read(currentUidProvider);
    final image = m.type == MessageType.image;
    final action = await showAppSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        Widget big(String v, IconData icon, String label) => Expanded(
              child: Material(
                color: const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(ctx, v),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(children: [
                      Icon(icon, color: Colors.white),
                      const SizedBox(height: 6),
                      Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
                    ]),
                  ),
                ),
              ),
            );
        Widget row(String v, IconData icon, String label, {bool danger = false}) => ListTile(
              leading: Icon(icon, color: danger ? const Color(0xFFFF453A) : Colors.white),
              title: Text(label, style: TextStyle(color: danger ? const Color(0xFFFF453A) : Colors.white)),
              onTap: () => Navigator.pop(ctx, v),
            );
        Widget group(List<Widget> rows) => Container(
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(14)),
              child: Column(children: rows),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: MediaThumbnail(
                    path: m.media!.path,
                    thumbPath: m.media!.thumbPath,
                    isVideo: m.type == MessageType.video,
                    width: 44,
                    height: 44,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_sender(ref, m), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(_when(m), style: const TextStyle(color: Colors.white60, fontSize: 13)),
                  ]),
                ),
                IconButton.filledTonal(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded),
                ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                big('save', Ionicons.downloadOutline, 'Save'),
                const SizedBox(width: 10),
                big('share', Ionicons.shareOutline, 'Share'),
                const SizedBox(width: 10),
                big('forward', Ionicons.arrowRedoOutline, 'Forward'),
              ]),
              group([row('status', Ionicons.apertureOutline, 'Add to status')]),
              group([
                if (image) row('profile', Ionicons.personCircleOutline, 'Set as my profile photo'),
                if (image) row('web', Ionicons.scanOutline, 'Search on web'),
                if (image) row('wallpaper', Ionicons.imageOutline, 'Set as wallpaper'),
                row('reply', Ionicons.arrowUndoOutline, 'Reply'),
              ]),
              if (!mine) group([row('report', Ionicons.warningOutline, 'Report', danger: true)]),
            ]),
          ),
        );
      },
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'save':
        await save(context, ref, [m]);
      case 'share':
        await share(context, ref, m);
      case 'forward':
        await forward(context, ref, [m], chatId);
      case 'status':
        await addToStatus(context, ref, m);
      case 'profile':
        await setProfilePhoto(context, ref, m);
      case 'web':
        await searchWeb(context, ref, m);
      case 'wallpaper':
        await setWallpaper(context, ref, m, chatId);
      case 'reply':
        ref.read(composerProvider(chatId).notifier).reply(m);
        // Back to the chat: the viewers are plain pushed routes on top of it.
        Navigator.of(context).popUntil((r) => r is! MaterialPageRoute || r.isFirst);
      case 'report':
        await showReportSheet(context, ref, reportedId: m.senderId, chatId: chatId, messageId: m.id);
    }
  }
}

/// Full-screen photos and videos of a chat (WhatsApp): swipe between them,
/// name and date on top, thumbnails, and share · forward · status · delete.
/// Opens [ChatMediaViewer] over the chat: the chat stays behind it (so a
/// swipe down reveals it, as on WhatsApp) and the viewer fades and grows in.
Route<void> chatMediaViewerRoute({required List<ChatMessage> items, required int initial, required String chatId}) =>
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => ChatMediaViewer(items: items, initial: initial, chatId: chatId),
      transitionsBuilder: (_, a, _, child) {
        final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(curved), child: child),
        );
      },
    );

class ChatMediaViewer extends ConsumerStatefulWidget {
  const ChatMediaViewer({super.key, required this.items, required this.initial, required this.chatId});
  final List<ChatMessage> items;
  final int initial;
  final String chatId;

  @override
  ConsumerState<ChatMediaViewer> createState() => _ChatMediaViewerState();
}

class _ChatMediaViewerState extends ConsumerState<ChatMediaViewer> with SingleTickerProviderStateMixin {
  late final _pages = PageController(initialPage: widget.initial);
  late int _i = widget.initial;
  late List<ChatMessage> _items = widget.items;
  bool _chrome = true;
  ChatMessage get _m => _items[_i];

  // ── Swipe down (or up) to close, like WhatsApp: the media follows the
  //    finger, shrinks and rounds while the black fades; let go far or fast
  //    enough and it closes by shrinking into a circle, else it springs back.
  Offset _drag = Offset.zero;
  bool _dragging = false;
  Offset? _down;
  int _pointers = 0;
  final _tracker = VelocityTracker.withKind(PointerDeviceKind.touch);

  /// The photo on screen is zoomed in: dragging pans it instead.
  bool _zoomed = false;

  /// 0 → 1 while it springs back (from [_releasedAt]) or closes.
  late final AnimationController _settle = AnimationController(vsync: this);
  Offset _releasedAt = Offset.zero;
  bool _closing = false;

  static const _closeDistance = 120.0;
  static const _closeVelocity = 700.0;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _settle.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent e) {
    _pointers++;
    _tracker.addPosition(e.timeStamp, e.position);
    if (_pointers == 1 && !_settle.isAnimating && !_closing) _down = e.position;
  }

  void _pointerMove(PointerMoveEvent e) {
    _tracker.addPosition(e.timeStamp, e.position);
    final start = _down;
    if (start == null || _pointers != 1 || _zoomed || _closing) return;
    final d = e.position - start;
    if (!_dragging) {
      // Only a mostly vertical move starts it; sideways stays the page swipe.
      if (d.distance < 12) return;
      if (d.dy.abs() <= d.dx.abs() * 1.4) {
        _down = null;
        return;
      }
      _dragging = true;
    }
    setState(() => _drag = d);
  }

  void _pointerEnd(PointerEvent e) {
    _pointers = (_pointers - 1).clamp(0, 10);
    _down = null;
    if (!_dragging) return;
    _dragging = false;
    final velocity = _tracker.getVelocity().pixelsPerSecond;
    final far = _drag.dy.abs() > _closeDistance;
    final fast = velocity.dy.abs() > _closeVelocity && velocity.dy.sign == _drag.dy.sign;
    _releasedAt = _drag;
    if (far || fast) {
      _closing = true;
      HapticFeedback.lightImpact();
      _settle.duration = const Duration(milliseconds: 280);
      _settle.forward(from: 0).then((_) {
        if (mounted) Navigator.of(context).pop();
      });
    } else {
      _settle.duration = const Duration(milliseconds: 240);
      _settle.forward(from: 0).then((_) {
        if (mounted) setState(() => _drag = Offset.zero);
      });
    }
  }

  /// Where the media is: under the finger, springing back, or closing.
  ({Offset offset, double scale, double radius, double circle, double backdrop}) _pose(Size screen) {
    double progressOf(Offset o) => (o.dy.abs() / (screen.height * 0.5)).clamp(0.0, 1.0);
    if (_closing) {
      final t = Curves.easeInCubic.transform(_settle.value);
      final p = progressOf(_releasedAt);
      return (
        offset: Offset.lerp(_releasedAt, _releasedAt * 1.5, t)!,
        scale: (1 - 0.35 * p) * (1 - 0.7 * t),
        radius: 28 * p,
        // The clip shrinks from the whole screen to nothing: a circle.
        circle: 1 - t,
        backdrop: (1 - p) * (1 - t),
      );
    }
    final o = _settle.isAnimating ? Offset.lerp(_releasedAt, Offset.zero, Curves.easeOutBack.transform(_settle.value))! : _drag;
    final p = progressOf(o);
    return (offset: o, scale: 1 - 0.35 * p, radius: 28 * p, circle: 1, backdrop: 1 - p);
  }

  Future<void> _delete() async {
    if (!await ChatMediaActions.delete(context, ref, [_m]) || !mounted) return;
    final next = [..._items]..removeAt(_i);
    if (next.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _items = next;
      _i = _i.clamp(0, next.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    Widget round(IconData icon, String tip, VoidCallback onTap) => IconButton(
          tooltip: tip,
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.12)),
          icon: Icon(icon, color: Colors.white),
        );
    final pose = _pose(MediaQuery.sizeOf(context));
    final moving = _dragging || _settle.isAnimating || _closing || _drag != Offset.zero;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(children: [
        // The black behind the media fades as it is dragged away.
        Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: pose.backdrop.clamp(0.0, 1.0)))),
        Listener(
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _pointerEnd,
          onPointerCancel: _pointerEnd,
          child: Transform.translate(
            offset: pose.offset,
            child: Transform.scale(
              scale: pose.scale,
              child: ClipPath(
                clipper: _CircleClip(pose.circle),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(pose.radius),
                  child: GestureDetector(
                    onTap: () => setState(() => _chrome = !_chrome),
                    child: PageView.builder(
                      controller: _pages,
                      // No page swipes while it is being dragged.
                      physics: moving ? const NeverScrollableScrollPhysics() : null,
                      itemCount: _items.length,
                      onPageChanged: (i) => setState(() {
                        _i = i;
                        _zoomed = false;
                      }),
                      itemBuilder: (_, i) {
                        final it = _items[i];
                        return it.type == MessageType.video
                            ? _VideoPage(path: it.media!.path, active: i == _i)
                            : _PhotoPage(
                                path: it.media!.path,
                                onZoomChanged: (z) {
                                  if (i == _i && z != _zoomed) setState(() => _zoomed = z);
                                },
                              );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_chrome && !moving) ...[
          // Top: back, sender and date.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.black54,
              child: SafeArea(
                bottom: false,
                child: Row(children: [
                  const SizedBox(width: 8),
                  round(Icons.chevron_left_rounded, 'Back', () => Navigator.pop(context)),
                  Expanded(
                    child: Column(children: [
                      Text(_sender(ref, m), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
                      Text(_when(m), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    ]),
                  ),
                  const SizedBox(width: 56),
                ]),
              ),
            ),
          ),
          // Bottom: caption, thumbnails, actions.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black54,
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if ((m.text ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: Text(m.text!, style: const TextStyle(color: Colors.white, fontSize: 15)),
                    ),
                  if (_items.length > 1)
                    SizedBox(
                      height: 52,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 3),
                        itemBuilder: (_, i) => GestureDetector(
                          onTap: () => _pages.jumpToPage(i),
                          child: Container(
                            decoration: BoxDecoration(border: i == _i ? Border.all(color: Colors.white, width: 2) : null),
                            child: MediaThumbnail(
                              path: _items[i].media!.path,
                              thumbPath: _items[i].media!.thumbPath,
                              isVideo: _items[i].type == MessageType.video,
                              width: i == _i ? 44 : 32,
                              height: 40,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                    child: Row(children: [
                      round(Ionicons.shareOutline, 'Share', () => ChatMediaActions.moreSheet(context, ref, m, widget.chatId)),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(24)),
                        child: Row(children: [
                          IconButton(
                            tooltip: 'Forward',
                            icon: const Icon(Ionicons.arrowRedoOutline, color: Colors.white),
                            onPressed: () => ChatMediaActions.forward(context, ref, [m], widget.chatId),
                          ),
                          IconButton(
                            tooltip: 'Add to status',
                            icon: const Icon(Ionicons.apertureOutline, color: Colors.white),
                            onPressed: () => ChatMediaActions.addToStatus(context, ref, m),
                          ),
                          IconButton(
                            tooltip: 'Save',
                            icon: const Icon(Ionicons.downloadOutline, color: Colors.white),
                            onPressed: () => ChatMediaActions.save(context, ref, [m]),
                          ),
                        ]),
                      ),
                      const Spacer(),
                      round(Ionicons.trashOutline, 'Delete', _delete),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _PhotoPage extends ConsumerWidget {
  const _PhotoPage({required this.path, this.onZoomChanged});
  final String path;

  /// True while zoomed in (a drag then pans the photo instead of closing).
  final ValueChanged<bool>? onZoomChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(storageUrlProvider(path)).value;
    if (url == null) return const Center(child: CircularProgressIndicator.adaptive());
    return PhotoView(
      imageProvider: NetworkImage(url),
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.covered * 4,
      heroAttributes: PhotoViewHeroAttributes(tag: path),
      backgroundDecoration: const BoxDecoration(color: Colors.transparent),
      scaleStateChangedCallback: (st) => onZoomChanged?.call(st != PhotoViewScaleState.initial),
    );
  }
}

class _VideoPage extends ConsumerStatefulWidget {
  const _VideoPage({required this.path, required this.active});
  final String path;
  final bool active;

  @override
  ConsumerState<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends ConsumerState<_VideoPage> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      // Downloaded once, then played from the phone (ChatMediaCache).
      final media = ref.read(mediaServiceProvider);
      final cache = ChatMediaCache.instance;
      final file = await cache.cached(widget.path) ?? await cache.fetch(widget.path, () => media.url(widget.path));
      final c = file != null
          ? VideoPlayerController.file(file)
          // The download failed: stream it this time.
          : VideoPlayerController.networkUrl(Uri.parse(await media.url(widget.path)));
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => _c = c);
      if (widget.active) await c.play();
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant _VideoPage old) {
    super.didUpdateWidget(old);
    // Swiped away: stop it.
    if (!widget.active) _c?.pause();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return _DownloadProgress(path: widget.path);
    return GestureDetector(
      onTap: () => c.value.isPlaying ? c.pause() : c.play(),
      child: Stack(alignment: Alignment.center, children: [
        AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
        if (!c.value.isPlaying) const Icon(Icons.play_circle_fill, size: 72, color: Colors.white70),
        Positioned(
          left: 0,
          right: 0,
          bottom: 150,
          child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
        ),
      ]),
    );
  }
}

/// An album (WhatsApp "You · 19 Photos"): every item one under the other.
/// Tap one to open it full screen; long press for reactions and actions.
class AlbumViewerScreen extends ConsumerWidget {
  const AlbumViewerScreen({super.key, required this.items, required this.chatId});

  /// Oldest first, as picked.
  final List<ChatMessage> items;
  final String chatId;

  Future<void> _actions(BuildContext context, WidgetRef ref, ChatMessage m, Rect anchor) async {
    final uid = ref.read(currentUidProvider)!;
    const quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
    final action = await showGlassMenu<String>(
      context,
      anchor: anchor,
      top: Builder(
        builder: (ctx) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: const Color(0xEE232A36), borderRadius: BorderRadius.circular(26)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final e in quick)
              GestureDetector(
                onTap: () => Navigator.pop(ctx, 'react:$e'),
                child: Padding(padding: const EdgeInsets.all(5), child: Text(e, style: const TextStyle(fontSize: 28))),
              ),
          ]),
        ),
      ),
      items: const [
        GlassMenuItem('reply', 'Reply', icon: Ionicons.arrowUndoOutline),
        GlassMenuItem('forward', 'Forward', icon: Ionicons.arrowRedoOutline),
        GlassMenuItem('save', 'Save', icon: Ionicons.downloadOutline),
        GlassMenuItem('more', 'More', icon: Ionicons.ellipsisHorizontal),
        GlassMenuItem('delete', 'Delete', icon: Ionicons.trashOutline, destructive: true, groupStart: true),
      ],
    );
    if (action == null || !context.mounted) return;
    if (action.startsWith('react:')) {
      final e = action.substring(6);
      await ref.read(chatRepositoryProvider).react(chatId, m.id, uid, m.reactions[uid] == e ? null : e).catchError((_) {});
      return;
    }
    switch (action) {
      case 'reply':
        ref.read(composerProvider(chatId).notifier).reply(m);
        Navigator.of(context).pop();
      case 'forward':
        await ChatMediaActions.forward(context, ref, [m], chatId);
      case 'save':
        await ChatMediaActions.save(context, ref, [m]);
      case 'more':
        await ChatMediaActions.moreSheet(context, ref, m, chatId);
      case 'delete':
        if (await ChatMediaActions.delete(context, ref, [m]) && context.mounted && items.length <= 1) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = items.first;
    final videos = items.where((m) => m.type == MessageType.video).length;
    final count = videos == 0
        ? '${items.length} Photos'
        : videos == items.length
            ? '${items.length} Videos'
            : '${items.length} items';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Column(children: [
          Text(_sender(ref, first), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
          Text(count, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Save all',
            icon: const Icon(Ionicons.downloadOutline),
            onPressed: () => ChatMediaActions.save(context, ref, items),
          ),
        ],
      ),
      body: ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (ctx, i) {
          final m = items[i];
          return Builder(
            builder: (itemCtx) => GestureDetector(
              onTap: () => Navigator.of(context).push(chatMediaViewerRoute(items: items, initial: i, chatId: chatId)),
              onLongPress: () {
                final box = itemCtx.findRenderObject() as RenderBox?;
                final anchor = box == null ? Rect.zero : box.localToGlobal(Offset.zero) & box.size;
                _actions(context, ref, m, anchor);
              },
              child: Stack(children: [
                m.type == MessageType.video
                    ? MediaThumbnail(
                        path: m.media!.path,
                        thumbPath: m.media!.thumbPath,
                        isVideo: true,
                        durationMs: m.media!.durationMs,
                        width: MediaQuery.sizeOf(context).width,
                        height: MediaQuery.sizeOf(context).width,
                      )
                    : StorageImage(m.media!.path, fit: BoxFit.fitWidth, width: MediaQuery.sizeOf(context).width),
                Positioned(
                  right: 10,
                  bottom: 8,
                  child: Text(
                    DateFormat('HH:mm').format(m.createdAt ?? DateTime.now()),
                    style: const TextStyle(color: Colors.white, fontSize: 12, shadows: [Shadow(blurRadius: 4)]),
                  ),
                ),
                if (m.reactions.isNotEmpty)
                  Positioned(
                    left: 10,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                      child: Text(m.reactions.values.toSet().join(' '), style: const TextStyle(fontSize: 14)),
                    ),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }
}


/// First time a video is opened: how much of it is on the phone yet.
class _DownloadProgress extends StatefulWidget {
  const _DownloadProgress({required this.path});
  final String path;

  @override
  State<_DownloadProgress> createState() => _DownloadProgressState();
}

class _DownloadProgressState extends State<_DownloadProgress> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // The download starts a moment after this page; pick up its progress.
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ChatMediaCache.instance.progress(widget.path)?.value;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 56,
          height: 56,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(
              value: p == null || p == 0 ? null : p,
              strokeWidth: 3,
              color: Colors.white,
              backgroundColor: Colors.white24,
            ),
            const Icon(Icons.arrow_downward_rounded, color: Colors.white, size: 22),
          ]),
        ),
        const SizedBox(height: 12),
        Text(
          p == null ? 'Loading video…' : 'Downloading ${(p * 100).round()}%',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ]),
    );
  }
}

/// A circle around the centre that covers the screen at [fraction] 1 and
/// shrinks to nothing at 0: the swipe-down close draws the media into a dot.
class _CircleClip extends CustomClipper<Path> {
  const _CircleClip(this.fraction);
  final double fraction;

  @override
  Path getClip(Size size) {
    if (fraction >= 1) return Path()..addRect(Offset.zero & size);
    final r = size.longestSide * 0.75 * fraction.clamp(0.0, 1.0);
    return Path()..addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: r));
  }

  @override
  bool shouldReclip(_CircleClip old) => old.fraction != fraction;
}
