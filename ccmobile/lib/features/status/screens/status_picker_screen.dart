import 'dart:io';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../../../core/routing/routes.dart';
import '../../devices/companion_guard.dart';
import '../../../core/media/video_edit.dart';
import '../../media/screens/camera_screen.dart';
import 'layout_status_screen.dart';
import 'voice_status_screen.dart';
import 'status_composer_screen.dart';
import '../domain/status_models.dart';

/// Opens the WhatsApp-style "add status" picker.
Future<void> openStatusPicker(BuildContext context) async {
  if (await blockIfCompanion(context, 'post status updates')) return;
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const StatusPickerScreen()),
  );
}

/// The status camera: recent media strip, gallery, tap for photo, hold for
/// video (up to 1:30), swipe to zoom. No video notes here.
Route<CameraResult> _statusCameraRoute() => MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const CameraCaptureScreen(allowVideoNote: false, maxVideo: StatusItem.maxVideo),
    );

/// Opens the in-app camera and then the editor.
Future<void> openStatusCamera(BuildContext context) async {
  if (await blockIfCompanion(context, 'post status updates')) return;
  if (!context.mounted) return;
  final nav = Navigator.of(context, rootNavigator: true);
  final got = await nav.push(_statusCameraRoute());
  if (got == null) return;
  await nav.push(_editorFor(got));
}

/// The editor for whatever came back: one item or several, each with the
/// full editing tools.
Route<void> _editorFor(CameraResult got, {ChatMediaTarget? chat}) => MaterialPageRoute<void>(
      builder: (_) => StatusMediaComposer.many(chat: chat, items: [
        for (final m in [(file: got.file, isVideo: got.isVideo), ...got.more]) (file: m.file, isVideo: m.isVideo, length: null),
      ]),
    );

/// Opens the media editor for a picked file, replacing the picker.
Future<void> _openComposer(BuildContext context, File file, bool isVideo, {ChatMediaTarget? chat}) async {
  await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
    builder: (_) => StatusMediaComposer(file: file, isVideo: isVideo, chat: chat),
  ));
}

/// Photos or videos that came from elsewhere (the chat camera, the system
/// picker): the same preview and editor before they go to [chat]. Nothing
/// is sent to a chat without being seen first.
Future<void> openChatMediaEditor(BuildContext context, ChatMediaTarget chat, List<StatusPick> items) {
  if (items.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => StatusMediaComposer.many(chat: chat, items: items),
  ));
}
/// The chat's "Photos" (WhatsApp): the same grid as status, numbered picks
/// from the start, then the same preview and editor, sent to [chat].
Future<void> openChatMediaPicker(BuildContext context, ChatMediaTarget chat) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => StatusPickerScreen(chat: chat)),
    );

/// Add status (WhatsApp): close, Photos | Albums, Text / Layout / Voice
/// tiles, a camera tile and the phone's photos and videos, newest first.
class StatusPickerScreen extends StatefulWidget {
  const StatusPickerScreen({super.key, this.chat});

  /// Set: picking for a chat (no Text / Layout / Voice, numbered picks).
  final ChatMediaTarget? chat;

  @override
  State<StatusPickerScreen> createState() => _StatusPickerScreenState();
}

class _StatusPickerScreenState extends State<StatusPickerScreen> {
  static const _pageSize = 90;

  bool _albumsTab = false;
  PermissionState? _permission;
  List<AssetPathEntity> _albums = const [];
  AssetPathEntity? _album;
  final List<AssetEntity> _assets = [];
  int _page = 0;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _opening = false;

  // Multi-select (long-press a tile or tap Select): ordered picks.
  static const _maxPick = 30;
  late bool _selecting = widget.chat != null;
  final List<AssetEntity> _picked = [];

  void _toggle(AssetEntity a) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_picked.any((x) => x.id == a.id)) {
        _picked.removeWhere((x) => x.id == a.id);
      } else if (_picked.length < _maxPick) {
        _picked.add(a);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You can post up to $_maxPick at a time.')));
      }
    });
  }

  /// Resolve the picked assets to files and open the multi-post screen.
  Future<void> _nextMany() async {
    if (_picked.isEmpty || _opening) return;
    setState(() => _opening = true);
    final items = <StatusPick>[];
    var skipped = 0;
    for (final a in _picked) {
      final f = await a.file;
      final video = a.type == AssetType.video;
      // Long videos are cut to 1:30 on upload; without trimming, skip them.
      if (f == null || (widget.chat == null && video && !VideoEdit.supported && a.videoDuration > StatusItem.maxVideo)) {
        skipped++;
        continue;
      }
      items.add((file: f, isVideo: video, length: video ? a.videoDuration : null));
    }
    if (!mounted) return;
    setState(() => _opening = false);
    if (skipped > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$skipped item${skipped == 1 ? '' : 's'} could not be added.')));
    }
    if (items.isEmpty) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => StatusMediaComposer.many(items: items, chat: widget.chat)));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await PhotoManager.requestPermissionExtend();
    if (!mounted) return;
    setState(() => _permission = state);
    if (!state.hasAccess) return;
    final albums = await PhotoManager.getAssetPathList(type: RequestType.common);
    if (!mounted) return;
    setState(() {
      _albums = albums;
      _album = albums.where((a) => a.isAll).firstOrNull ?? albums.firstOrNull;
    });
    await _reload();
  }

  Future<void> _reload() async {
    _assets.clear();
    _page = 0;
    _hasMore = true;
    await _more();
  }

  Future<void> _more() async {
    final album = _album;
    if (album == null || _loadingMore || !_hasMore) return;
    _loadingMore = true;
    final next = await album.getAssetListPaged(page: _page, size: _pageSize);
    if (!mounted) return;
    setState(() {
      _assets.addAll(next);
      _page++;
      _hasMore = next.length == _pageSize;
      _loadingMore = false;
    });
  }

  Future<void> _pickAsset(AssetEntity a) async {
    if (_opening) return;
    HapticFeedback.selectionClick();
    final video = a.type == AssetType.video;
    // Long videos are trimmed to 1:30 in the editor.
    if (video && !VideoEdit.supported && a.videoDuration > StatusItem.maxVideo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Status videos can be up to 1 minute 30 seconds. Choose a shorter video.')),
      );
      return;
    }
    setState(() => _opening = true);
    final file = await a.file;
    if (!mounted) return;
    setState(() => _opening = false);
    if (file == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This item could not be opened. It may still be downloading from iCloud.')));
      return;
    }
    await _openComposer(context, file, video, chat: widget.chat);
  }

  Future<void> _camera() async {
    final got = await Navigator.of(context).push(_statusCameraRoute());
    if (got == null || !mounted) return;
    await Navigator.of(context).pushReplacement(_editorFor(got, chat: widget.chat));
  }

  /// Limited/denied access fallback: the system picker still works.
  Future<void> _systemPicker() async {
    final picked = await ImagePicker().pickMultipleMedia(maxWidth: 2048, imageQuality: 90, limit: _maxPick);
    if (picked.isEmpty || !mounted) return;
    bool isVideo(XFile x) =>
        (x.mimeType ?? '').startsWith('video/') ||
        const {'mp4', 'mov', 'm4v', '3gp', 'webm', 'mkv'}.contains(x.path.split('.').last.toLowerCase());
    final items = [for (final x in picked) (file: File(x.path), isVideo: isVideo(x))];
    await Navigator.of(context).pushReplacement(_editorFor(
      (file: items.first.file, isVideo: items.first.isVideo, videoNote: false, more: items.skip(1).toList()),
      chat: widget.chat,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(children: [
          Container(
            color: const Color(0xFF1C1C1E),
            padding: EdgeInsets.fromLTRB(16, top + 8, 16, 14),
            child: Column(children: [
              Row(children: [
                _DarkCircle(icon: Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.pop(context)),
                Expanded(
                  child: Center(
                    child: _Segmented(
                      left: 'Photos',
                      right: 'Albums',
                      rightSelected: _albumsTab,
                      onChanged: (albums) => setState(() => _albumsTab = albums),
                    ),
                  ),
                ),
                if (widget.chat != null)
                  const SizedBox(width: 76)
                else
                SizedBox(
                  width: 76,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(76, 40)),
                    onPressed: () => setState(() {
                      _selecting = !_selecting;
                      if (!_selecting) _picked.clear();
                    }),
                    // One line always: "Cancel" used to wrap to "Canc / el".
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _selecting ? 'Cancel' : 'Select',
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ]),
              if (widget.chat == null) ...[
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: _ToolTile(
                    icon: Icons.text_fields_rounded,
                    glyph: 'Aa',
                    label: 'Text',
                    onTap: () {
                      final router = GoRouter.of(context);
                      Navigator.pop(context);
                      router.push(Routes.statusComposer);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ToolTile(
                    icon: Icons.space_dashboard_outlined,
                    label: 'Layout',
                    onTap: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(builder: (_) => const LayoutStatusScreen()),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ToolTile(
                    icon: Icons.mic_none_rounded,
                    label: 'Voice',
                    onTap: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(builder: (_) => const VoiceStatusScreen()),
                    ),
                  ),
                ),
              ]),
              ],
            ]),
          ),
          Expanded(child: Stack(children: [_body(), if (_opening) const Center(child: CircularProgressIndicator.adaptive())])),
          if (_selecting)
            Container(
              color: const Color(0xFF1C1C1E),
              padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 10),
              child: Row(children: [
                Expanded(
                  child: Text(
                    _picked.isEmpty ? 'Tap photos and videos to select' : '${_picked.length} selected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ),
                FilledButton(
                  // Beside an Expanded label: the theme's full-width minimum would be infinite.
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, minimumSize: const Size(88, 40)),
                  onPressed: _picked.isEmpty || _opening ? null : _nextMany,
                  child: Text(_picked.isEmpty ? 'Next' : 'Next (${_picked.length})'),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Future<void> _preview(AssetEntity a) async {
    HapticFeedback.mediumImpact();
    final picked = _picked.any((x) => x.id == a.id);
    final action = await showGeneralDialog<_PreviewAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close preview',
      barrierColor: Colors.black.withValues(alpha: 0.75),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _AssetPreview(asset: a, picked: picked, selecting: _selecting),
      transitionBuilder: (_, anim, _, child) {
        final t = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
        return FadeTransition(opacity: anim, child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(t), child: child));
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _PreviewAction.use:
        if (_selecting) {
          if (!_picked.any((x) => x.id == a.id)) _toggle(a);
          if (_picked.isNotEmpty) await _nextMany();
        } else {
          await _pickAsset(a);
        }
      case _PreviewAction.select:
        if (!_selecting) setState(() => _selecting = true);
        _toggle(a);
    }
  }

  Widget _body() {
    final p = _permission;
    if (p == null) return const Center(child: CircularProgressIndicator.adaptive());
    if (!p.hasAccess) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.photo_library_outlined, color: Colors.white54, size: 56),
            const SizedBox(height: 12),
            const Text('Allow access to your photos to share them as a status.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15)),
            const SizedBox(height: 16),
            FilledButton(onPressed: PhotoManager.openSetting, child: const Text('Open Settings')),
            TextButton(onPressed: _systemPicker, child: const Text('Choose from library')),
          ]),
        ),
      );
    }
    if (_albumsTab) {
      return ListView.separated(
        padding: const EdgeInsets.only(bottom: 40),
        itemCount: _albums.length,
        separatorBuilder: (_, _) => const Divider(height: 0.5, color: Colors.white12, indent: 84),
        itemBuilder: (_, i) => _AlbumRow(
          album: _albums[i],
          selected: _albums[i].id == _album?.id,
          onTap: () async {
            setState(() {
              _album = _albums[i];
              _albumsTab = false;
            });
            await _reload();
          },
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _more();
        return false;
      },
      child: GridView.builder(
        padding: const EdgeInsets.only(top: 2, bottom: 40),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
        itemCount: _assets.length + 1,
        itemBuilder: (_, i) {
          if (i == 0) {
            return InkWell(
              onTap: _camera,
              child: const ColoredBox(
                color: Color(0xFF2C2C2E),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.photo_camera_rounded, color: Colors.white, size: 34),
                  SizedBox(height: 4),
                  Text('Camera', style: TextStyle(color: Colors.white, fontSize: 13)),
                ]),
              ),
            );
          }
          final a = _assets[i - 1];
          final order = _picked.indexWhere((x) => x.id == a.id);
          return GestureDetector(
            onTap: () => _selecting ? _toggle(a) : _pickAsset(a),
            // Long press: preview the photo or play the video (like iOS Photos).
            onLongPress: () => _preview(a),
            child: Stack(fit: StackFit.expand, children: [
              _AssetThumb(asset: a),
              if (_selecting) ...[
                if (order >= 0) const ColoredBox(color: Color(0x55000000)),
                Positioned(
                  top: 5,
                  right: 5,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: order >= 0 ? const Color(0xFF25D366) : Colors.black26,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.6),
                    ),
                    child: order >= 0
                        ? Text('${order + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800))
                        : null,
                  ),
                ),
              ],
            ]),
          );
        },
      ),
    );
  }
}

enum _PreviewAction { use, select }

/// Long-press preview: the full photo, or the video playing (muted until the
/// speaker is tapped), with Use and Select actions underneath.
class _AssetPreview extends StatefulWidget {
  const _AssetPreview({required this.asset, required this.picked, required this.selecting});
  final AssetEntity asset;
  final bool picked;
  final bool selecting;

  @override
  State<_AssetPreview> createState() => _AssetPreviewState();
}

class _AssetPreviewState extends State<_AssetPreview> {
  Uint8List? _image;
  VideoPlayerController? _video;
  bool _muted = true;
  bool _failed = false;

  bool get _isVideo => widget.asset.type == AssetType.video;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = widget.asset;
    // A sharp still first, so something shows at once (also the video poster).
    final still = await a.thumbnailDataWithSize(const ThumbnailSize(1080, 1080), quality: 90);
    if (!mounted) return;
    setState(() => _image = still);
    if (!_isVideo) return;
    final file = await a.file;
    if (!mounted) return;
    if (file == null) {
      setState(() => _failed = true);
      return;
    }
    final c = VideoPlayerController.file(file);
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0);
      await c.play();
    } catch (_) {
      await c.dispose();
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    setState(() => _video = c);
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final a = widget.asset;
    final ratio = (a.width > 0 && a.height > 0) ? a.width / a.height : 1.0;
    final v = _video;
    Widget media;
    if (v != null && v.value.isInitialized) {
      media = AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v));
    } else if (_image != null) {
      media = AspectRatio(aspectRatio: ratio, child: Image.memory(_image!, fit: BoxFit.cover, gaplessPlayback: true));
    } else {
      media = AspectRatio(aspectRatio: ratio, child: const ColoredBox(color: Color(0xFF2C2C2E), child: Center(child: CircularProgressIndicator.adaptive())));
    }
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height * 0.62, maxWidth: size.width - 40),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(alignment: Alignment.center, children: [
                  media,
                  if (_isVideo && v != null)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: _muted ? 'Play sound' : 'Mute',
                          icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 20),
                          onPressed: () {
                            setState(() => _muted = !_muted);
                            v.setVolume(_muted ? 0 : 1);
                          },
                        ),
                      ),
                    ),
                  if (_isVideo)
                    Positioned(
                      left: 10,
                      bottom: 12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.videocam_rounded, color: Colors.white, size: 14),
                            const SizedBox(width: 4),
                            Text(_AssetThumbState._duration(a.videoDuration), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      ),
                    ),
                  if (_failed)
                    const Positioned(
                      top: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.all(Radius.circular(10))),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Text('Video preview not available', style: TextStyle(color: Colors.white, fontSize: 12)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Material(
                color: const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                    title: Text(widget.selecting ? 'Add and continue' : 'Use this ${_isVideo ? 'video' : 'photo'}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    onTap: () => Navigator.pop(context, _PreviewAction.use),
                  ),
                  const Divider(height: 0.5, color: Colors.white12),
                  ListTile(
                    leading: Icon(widget.picked ? Icons.remove_circle_outline_rounded : Icons.check_circle_outline_rounded, color: Colors.white),
                    title: Text(widget.picked ? 'Deselect' : 'Select', style: const TextStyle(color: Colors.white)),
                    onTap: () => Navigator.pop(context, _PreviewAction.select),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _AssetThumb extends StatefulWidget {
  const _AssetThumb({required this.asset});
  final AssetEntity asset;

  @override
  State<_AssetThumb> createState() => _AssetThumbState();
}

class _AssetThumbState extends State<_AssetThumb> {
  late final Future<Uint8List?> _thumb = widget.asset.thumbnailDataWithSize(const ThumbnailSize.square(240), quality: 80);

  @override
  Widget build(BuildContext context) {
    final a = widget.asset;
    return Stack(fit: StackFit.expand, children: [
      FutureBuilder<Uint8List?>(
        future: _thumb,
        builder: (_, s) => s.data == null
            ? const ColoredBox(color: Color(0xFF2C2C2E))
            : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
      ),
      if (a.type == AssetType.video)
        Positioned(
          left: 5,
          bottom: 4,
          child: Text(
            _duration(a.videoDuration),
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 3)]),
          ),
        ),
    ]);
  }

  static String _duration(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _AlbumRow extends StatelessWidget {
  const _AlbumRow({required this.album, required this.selected, required this.onTap});
  final AssetPathEntity album;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Object>>(
        future: Future.wait<Object>([album.assetCountAsync, album.getAssetListRange(start: 0, end: 1)]),
        builder: (_, s) {
          final count = s.data == null ? null : s.data![0] as int;
          final first = s.data == null ? null : (s.data![1] as List<AssetEntity>).firstOrNull;
          return ListTile(
            onTap: onTap,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 56, height: 56, child: first == null ? const ColoredBox(color: Color(0xFF2C2C2E)) : _AssetThumb(asset: first)),
            ),
            title: Text(album.isAll ? 'Recents' : album.name, style: const TextStyle(color: Colors.white, fontSize: 16)),
            subtitle: Text(count == null ? '' : '$count', style: const TextStyle(color: Colors.white54)),
            trailing: selected ? const Icon(Icons.check_rounded, color: Colors.white) : const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          );
        },
      );
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.icon, required this.label, required this.onTap, this.glyph});
  final IconData icon;

  /// Text drawn instead of the icon ("Aa" for text status).
  final String? glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF2C2C2E),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: SizedBox(
            height: 74,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (glyph != null)
                Text(glyph!, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w600, height: 1.1))
              else
                Icon(icon, color: Colors.white, size: 26),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
            ]),
          ),
        ),
      );
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.left, required this.right, required this.rightSelected, required this.onChanged});
  final String left;
  final String right;
  final bool rightSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String t, bool on, bool value) => GestureDetector(
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(color: on ? const Color(0xFF48484A) : Colors.transparent, borderRadius: BorderRadius.circular(18)),
            child: Text(t, style: TextStyle(color: on ? Colors.white : Colors.white70, fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(21)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg(left, !rightSelected, false), seg(right, rightSelected, true)]),
    );
  }
}

/// Round dark button used on the black status screens.
class _DarkCircle extends StatelessWidget {
  const _DarkCircle({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: const Color(0xFF2C2C2E),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white)),
          ),
        ),
      );
}
