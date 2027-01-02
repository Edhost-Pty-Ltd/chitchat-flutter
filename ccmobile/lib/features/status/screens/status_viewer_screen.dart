import 'package:flutter/services.dart';

import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:video_player/video_player.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/widgets/composer.dart';
import '../../chats/widgets/report_sheet.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../../devices/companion_guard.dart';
import '../data/status_media_cache.dart';
import '../data/status_reply_thumb.dart';
import '../widgets/status_video_thumb.dart';
import '../data/status_repository.dart';
import '../providers/status_upload.dart';
import 'status_composer_screen.dart';
import '../widgets/status_actions.dart';
import '../widgets/status_audio.dart';
import '../widgets/status_insights_sheet.dart';
import '../widgets/status_interactive_layer.dart';
import '../../../app/brand_config.dart';
import '../domain/status_models.dart';
import '../../../core/widgets/app_sheet.dart';

/// Full-screen status viewer (RN StatusViewer). [queue] is the order of
/// people to continue with after [ownerUid]'s statuses end.
class StatusViewerScreen extends ConsumerStatefulWidget {
  const StatusViewerScreen({
    super.key,
    required this.ownerUid,
    this.queue = const [],
    this.startStatusId,
    this.archived,
  });

  /// Expired statuses from the archive: shown as-is, without live views.
  final List<StatusItem>? archived;

  final String ownerUid;
  final List<String> queue;

  /// Open at this status (My status list); otherwise at the first unseen one.
  final String? startStatusId;

  @override
  ConsumerState<StatusViewerScreen> createState() => _StatusViewerScreenState();
}

class _StatusViewerScreenState extends ConsumerState<StatusViewerScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(vsync: this)
    ..addStatusListener(_onProgressDone);
  late List<String> _owners;
  late int _ownerIdx;
  int _index = 0;
  bool _started = false;
  String? _shownId;
  VideoPlayerController? _video;
  AudioPlayer? _voice;

  /// Background audio clip of a photo or text status.
  AudioPlayer? _bgm;
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();
  bool _paused = false;

  /// Paused with the centre button: stays paused until that button is tapped
  /// again (closing a menu or lifting a long press does not resume it).
  bool _userPaused = false;

  /// Where the video was when it paused, so resuming continues from there.
  Duration? _pausedAt;

  // Reply composer / keyboard state.
  bool _replyActive = false;
  String? _replyChatId;
  String? _replyChatOwner;
  bool _openingChat = false;

  // Video seeking (realtime while dragging; one seek in flight at a time).
  bool _seeking = false;
  bool _seekBusy = false;
  Duration? _pendingSeek;
  double _dragY = 0;

  // Floating reaction burst feedback.
  String? _burstEmoji;
  int _burstSeq = 0;

  String get _owner => _owners[_ownerIdx];

  /// 1 when moving to the next person, -1 to the previous (slide direction).
  int _ownerDir = 1;
  double _dragX = 0;
  bool get _isMine => _owner == ref.read(currentUidProvider);

  @override
  void initState() {
    super.initState();
    _owners = widget.queue.contains(widget.ownerUid)
        ? widget.queue
        : [widget.ownerUid];
    _ownerIdx = _owners.indexOf(widget.ownerUid);
    _replyFocus.addListener(_onReplyFocusChange);
  }

  void _onReplyFocusChange() {
    if (!mounted) return;
    if (_replyFocus.hasFocus && !_replyActive) {
      setState(() => _replyActive = true);
      _ensureReplyChat(_owner);
    }
    setState(() {});
    _setPaused(_replyActive || _replyFocus.hasFocus);
  }

  @override
  void dispose() {
    _protect(false);
    _progress.dispose();
    _video?.removeListener(_syncVideoProgress);
    _video?.dispose();
    _voice?.dispose();
    _bgm?.dispose();
    _reply.dispose();
    _replyFocus.removeListener(_onReplyFocusChange);
    _replyFocus.dispose();
    super.dispose();
  }

  void _triggerBurst(String emoji) {
    setState(() {
      _burstEmoji = emoji;
      _burstSeq++;
    });
  }

  /// Opens the direct chat with [ownerUid] so the full [Composer]
  /// (photos, contacts, files, voice notes, location, polls) can send straight to it.
  Future<void> _ensureReplyChat(String ownerUid) async {
    if (_replyChatOwner == ownerUid && _replyChatId != null) return;
    if (_openingChat) return;
    _openingChat = true;
    try {
      final chatId = await ref
          .read(chatRepositoryProvider)
          .openDirectChat(ownerUid);
      if (!mounted || _owner != ownerUid) return;
      setState(() {
        _replyChatId = chatId;
        _replyChatOwner = ownerUid;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _openingChat = false;
    }
  }

  /// Immediately opens the reply mode and brings up the keyboard on the first frame.
  void _openReplyComposer() {
    if (_isMine || widget.archived != null) return;
    setState(() => _replyActive = true);
    _setPaused(true);
    _ensureReplyChat(_owner);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(_replyFocus);
      }
    });
  }

  void _closeReplyComposer() {
    _replyFocus.unfocus();
    FocusScope.of(context).unfocus();
    if (_replyActive) {
      setState(() => _replyActive = false);
      _setPaused(false);
    }
  }

  List<StatusItem> _items() {
    if (widget.archived != null) return widget.archived!;
    if (_isMine) return ref.watch(myStatusesProvider).value ?? const [];
    final feed = ref.watch(statusFeedProvider).value;
    if (feed == null) return const [];
    for (final g in [...feed.recent, ...feed.viewed, ...feed.hidden]) {
      if (g.ownerId == _owner) return g.items;
    }
    return const [];
  }

  // ── Screenshot protection ──
  // Someone else's status that does not allow resharing cannot be
  // screenshotted or screen-recorded while it is on screen (blank capture on
  // iOS, FLAG_SECURE on Android). Mine, and reshareable ones, can.
  bool _protected = false;
  void _protect(bool on) {
    if (on == _protected) return;
    _protected = on;
    final ns = NoScreenshot.instance;
    unawaited(
      (on ? ns.screenshotOff() : ns.screenshotOn()).catchError((_) => false),
    );
  }

  /// Start showing [s]: reset the bar, load video, record the view.
  Future<void> _show(StatusItem s) async {
    _shownId = s.id;
    _pausedAt = null;
    // The centre pause belongs to the status it was pressed on.
    if (_userPaused) {
      setState(() => _userPaused = false);
      _paused = _replyActive || _replyFocus.hasFocus;
    }
    _protect(!_isMine && !s.allowReshare);
    _progress
      ..stop()
      ..value = 0;
    final old = _video;
    _video = null;
    _pendingSeek = null;
    _seeking = false;
    old?.removeListener(_syncVideoProgress);
    await old?.dispose();
    final oldVoice = _voice;
    _voice = null;
    await oldVoice?.dispose();
    final oldBgm = _bgm;
    _bgm = null;
    await oldBgm?.dispose();
    unawaited(_startAudio(s));
    if (!_isMine && widget.archived == null) {
      final me = ref.read(meProvider);
      unawaited(
        ref
            .read(statusRepositoryProvider)
            .markViewed(
              s,
              me.uid,
              me.bestName,
              recordOnServer: !ref.read(isCompanionProvider),
            )
            .then((_) => ref.read(viewedStatusesProvider.notifier).refresh()),
      );
      // Pre-warm the direct chatId in the background so swipe-up is instant.
      unawaited(_ensureReplyChat(s.ownerId));
    }
    if (s.isVideo && s.mediaPath != null) {
      try {
        // Downloaded already (StatusPrefetcher): play the file. Otherwise
        // stream it now and keep a copy for next time.
        final cache = ref.read(statusMediaCacheProvider);
        final local = await cache.cached(s.mediaPath!);
        final VideoPlayerController c;
        if (local != null) {
          c = VideoPlayerController.file(local);
        } else {
          final url = await ref.read(mediaServiceProvider).url(s.mediaPath!);
          if (!mounted) return;
          c = VideoPlayerController.networkUrl(Uri.parse(url));
          // Keep a copy (and its thumbnail) for the next time.
          final path = s.mediaPath!;
          // The app's container outlives this screen (the download may not).
          final container = ProviderScope.containerOf(context, listen: false);
          unawaited(
            cache.fetch(path).then((f) async {
              if (f != null &&
                  s.thumbPath == null &&
                  await cache.videoThumb(path) != null) {
                container.invalidate(statusVideoThumbProvider(path));
              }
            }),
          );
        }
        await c.initialize();
        if (!mounted || _shownId != s.id) {
          await c.dispose();
          return;
        }
        if (s.muted) await c.setVolume(0);
        c.addListener(_syncVideoProgress);
        setState(() => _video = c);
        _progress.duration = c.value.duration > Duration.zero
            ? c.value.duration
            : s.showFor;
        if (!_paused) {
          await c.play();
          _progress.forward(from: 0);
        }
      } catch (e) {
        if (mounted) showError(context, e);
        _progress.duration = s.showFor;
        _progress.forward(from: 0);
      }
    } else if (s.isVoice && s.mediaPath != null) {
      _progress.duration = s.showFor;
      try {
        final cache = ref.read(statusMediaCacheProvider);
        final local = await cache.cached(s.mediaPath!);
        final p = AudioPlayer();
        final Duration? length;
        if (local != null) {
          length = await p.setFilePath(local.path);
        } else {
          length = await p.setUrl(
            await ref.read(mediaServiceProvider).url(s.mediaPath!),
          );
          unawaited(cache.fetch(s.mediaPath!));
        }
        if (!mounted || _shownId != s.id) {
          await p.dispose();
          return;
        }
        _voice = p;
        if (length != null && length > Duration.zero) {
          _progress.duration = length;
        }
        if (!_paused) {
          unawaited(p.play());
          _progress.forward(from: 0);
        }
      } catch (e) {
        if (mounted) showError(context, e);
        _progress.forward(from: 0);
      }
    } else {
      _progress.duration = s.showFor;
      if (!_paused) _progress.forward(from: 0);
    }
  }

  void _syncVideoProgress() {
    final v = _video;
    if (v == null || _seeking || !v.value.isInitialized) return;
    final total = v.value.duration.inMilliseconds;
    if (total <= 0) return;
    final target = (v.value.position.inMilliseconds / total).clamp(0.0, 1.0);
    if ((_progress.value - target).abs() > 0.03) {
      _progress.value = target;
      if (!_paused && v.value.isPlaying) _progress.forward();
    }
  }

  void _seekStart() {
    _seeking = true;
    _progress.stop();
    _video?.pause();
  }

  void _seekUpdate(double ratio) {
    final v = _video;
    if (v == null) return;
    ratio = ratio.clamp(0.0, 0.995);
    _progress.value = ratio;
    _queueSeek(
      Duration(milliseconds: (v.value.duration.inMilliseconds * ratio).round()),
    );
  }

  void _seekEnd(double ratio) {
    _seekUpdate(ratio);
    _seeking = false;
    // Scrubbed on purpose: resume from the new spot.
    _pausedAt = null;
    if (!_paused && _progress.value < 1) {
      _video?.play();
      _progress.forward();
    }
  }

  Future<void> _queueSeek(Duration to) async {
    final v = _video;
    if (v == null) return;
    if (_seekBusy) {
      _pendingSeek = to;
      return;
    }
    _seekBusy = true;
    try {
      await v.seekTo(to);
      while (_pendingSeek != null && identical(v, _video)) {
        final next = _pendingSeek!;
        _pendingSeek = null;
        await v.seekTo(next);
      }
    } catch (_) {
    } finally {
      _seekBusy = false;
    }
  }

  void _onProgressDone(AnimationStatus status) {
    if (status == AnimationStatus.completed) _next();
  }

  void _setPaused(bool paused) {
    // The centre button's pause wins until it is tapped again.
    paused = paused || _userPaused;
    final was = _paused;
    _paused = paused;
    final v = _video;
    if (paused) {
      if (!was && v != null && v.value.isInitialized) {
        _pausedAt = v.value.position;
      }
      _progress.stop();
      v?.pause();
      _voice?.pause();
      _bgm?.pause();
    } else if (_progress.duration != null && _progress.value < 1) {
      // Continue where it stopped: if the player came back at the start
      // (it can reset while another screen or menu is on top), seek back.
      final at = _pausedAt;
      _pausedAt = null;
      if (v != null &&
          v.value.isInitialized &&
          at != null &&
          v.value.position + const Duration(milliseconds: 600) < at) {
        final total = v.value.duration.inMilliseconds;
        if (total > 0) {
          _progress.value = (at.inMilliseconds / total).clamp(0.0, 1.0);
        }
        unawaited(
          v.seekTo(at).then((_) {
            if (!_paused && identical(v, _video)) v.play();
          }),
        );
      } else {
        v?.play();
      }
      _progress.forward();
      _voice?.play();
      _bgm?.play();
    }
  }

  /// The owner's audio clip behind a photo or text status. It loops for as
  /// long as the status shows, and waits while the status is paused.
  Future<void> _startAudio(StatusItem s) async {
    final path = s.audioPath;
    if (path == null || s.isVideo || s.isVoice) return;
    try {
      final cache = ref.read(statusMediaCacheProvider);
      final local = await cache.cached(path);
      final p = AudioPlayer();
      if (local != null) {
        await p.setFilePath(local.path);
      } else {
        await p.setUrl(await ref.read(mediaServiceProvider).url(path));
        unawaited(cache.fetch(path));
      }
      // A clip kept inside a longer file plays only its part.
      final start = s.audioStartMs ?? 0;
      final clip = s.audioMs ?? 15000;
      if (start > 0) {
        await p.setClip(
          start: Duration(milliseconds: start),
          end: Duration(milliseconds: start + clip),
        );
      }
      await p.setLoopMode(LoopMode.one);
      if (!mounted || _shownId != s.id) {
        await p.dispose();
        return;
      }
      _bgm = p;
      if (!_paused) unawaited(p.play());
    } catch (_) {
      // No sound is better than an error over the picture.
    }
  }

  Future<void> _showInsights(StatusItem s) async {
    _setPaused(true);
    await showStatusInsightsSheet(context, s);
    if (mounted) _setPaused(false);
  }

  void _toggleUserPause() {
    setState(() => _userPaused = !_userPaused);
    _setPaused(_userPaused || _replyActive || _replyFocus.hasFocus);
  }

  /// Tap (right side) / status ended: this person's next status, and after
  /// their last one the next person's.
  void _next() {
    final items = _items();
    if (_index < items.length - 1) {
      setState(() => _index++);
    } else {
      _nextOwner();
    }
  }

  /// Swipe left: straight to the next person (after the last one, close).
  void _nextOwner() {
    if (_ownerIdx < _owners.length - 1) {
      HapticFeedback.selectionClick();
      setState(() {
        _ownerDir = 1;
        _ownerIdx++;
        _index = 0;
        _replyChatId = null;
        _replyChatOwner = null;
      });
    } else {
      _close();
    }
  }

  /// Swipe right: the previous person, from their first status.
  void _prevOwner() {
    if (_ownerIdx > 0) {
      HapticFeedback.selectionClick();
      setState(() {
        _ownerDir = -1;
        _ownerIdx--;
        _index = 0;
        _replyChatId = null;
        _replyChatOwner = null;
      });
    } else {
      _show(_items()[_index]);
    }
  }

  void _prev() {
    if (_index > 0) {
      setState(() => _index--);
    } else {
      _prevOwner();
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items();
    if (items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return const Scaffold(backgroundColor: Colors.black);
    }
    if (!_started && items.isNotEmpty) {
      _started = true;
      final start = widget.startStatusId;
      final viewed = ref.read(viewedStatusesProvider);
      final i = start != null
          ? items.indexWhere((x) => x.id == start)
          : (_isMine ? -1 : items.indexWhere((x) => !viewed.contains(x.id)));
      if (i > 0) _index = i;
    }
    if (_index >= items.length) _index = items.length - 1;
    final s = items[_index];
    if (_shownId != s.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shownId != s.id) _show(s);
      });
    }
    final name = _isMine ? 'My status' : ref.watch(displayNameProvider(_owner));
    final photo = ref.watch(userProfileProvider(_owner)).value?.photoPath;
    final mediaQuery = MediaQuery.of(context);
    final isReplying = _replyActive || _replyFocus.hasFocus;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: GestureDetector(
        onLongPressStart: (_) => _setPaused(true),
        onLongPressEnd: (_) {
          if (!isReplying) _setPaused(false);
        },
        onVerticalDragUpdate: (d) =>
            setState(() => _dragY = (_dragY + d.delta.dy).clamp(-200.0, 400.0)),
        onVerticalDragEnd: (d) {
          final velocity = d.primaryVelocity ?? 0;
          if (_dragY > 120 || velocity > 650) {
            if (isReplying) {
              _closeReplyComposer();
            } else {
              _close();
            }
          } else if (_dragY < -60 || velocity < -450) {
            if (widget.archived == null) {
              _isMine ? _showViews(s) : _openReplyComposer();
            }
          }
          setState(() => _dragY = 0);
        },
        onTapUp: (d) {
          if (isReplying) {
            _closeReplyComposer();
            return;
          }
          d.globalPosition.dx < mediaQuery.size.width / 3 ? _prev() : _next();
        },
        // Swipe sideways: next / previous person (taps stay within a person).
        onHorizontalDragStart: isReplying ? null : (_) => _setPaused(true),
        onHorizontalDragUpdate: isReplying
            ? null
            : (d) => setState(
                () => _dragX = (_dragX + d.delta.dx).clamp(-160.0, 160.0),
              ),
        onHorizontalDragEnd: isReplying
            ? null
            : (d) {
                final v = d.primaryVelocity ?? 0;
                final dx = _dragX;
                setState(() => _dragX = 0);
                _setPaused(_userPaused);
                if (dx < -60 || v < -450) {
                  _nextOwner();
                } else if (dx > 60 || v > 450) {
                  _prevOwner();
                }
              },
        onHorizontalDragCancel: () {
          setState(() => _dragX = 0);
          _setPaused(_userPaused);
        },
        child: Transform.translate(
          offset: Offset(_dragX * 0.35, _dragY > 0 && !isReplying ? _dragY : 0),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) {
              final incoming = child.key == ValueKey(_owner);
              final from = Offset(
                incoming ? _ownerDir.toDouble() : -_ownerDir.toDouble(),
                0,
              );
              return SlideTransition(
                position: Tween(begin: from, end: Offset.zero).animate(anim),
                child: child,
              );
            },
            child: Stack(
              key: ValueKey(_owner),
              fit: StackFit.expand,
              children: [
                // 1. Main Media Content
                _Content(item: s, video: _video),
                // Poll, question, link and place stickers.
                if (s.interactives.isNotEmpty && !isReplying)
                  Positioned.fill(
                    child: StatusInteractiveLayer(
                      item: s,
                      isMine: _isMine,
                      archived: widget.archived != null,
                      onPause: _setPaused,
                      onInsights: widget.archived == null
                          ? () => _showInsights(s)
                          : null,
                    ),
                  ),

                // 2. Top Vignette Scrim
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 150,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x99000000), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Bottom Vignette Scrim
                const Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 200,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0xCC000000), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),

                // 4. Frosted blur scrim when reply composer / keyboard is open
                if (isReplying && !_isMine && widget.archived == null)
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _closeReplyComposer,
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(color: const Color(0x55000000)),
                      ),
                    ),
                  ),

                // 5. Floating Reaction Burst
                if (_burstEmoji != null)
                  _ReactionBurst(key: ValueKey(_burstSeq), emoji: _burstEmoji!),

                // Centre play/pause (videos): stop on a frame to read the caption.
                if (s.isVideo &&
                    _video != null &&
                    _video!.value.isInitialized &&
                    !isReplying)
                  Center(
                    child: _CentrePause(
                      paused: _userPaused,
                      onTap: _toggleUserPause,
                    ),
                  ),

                // 6. Mentions
                if (s.mentionNames.isNotEmpty && !isReplying)
                  Positioned(
                    left: Gap.md,
                    right: Gap.md,
                    bottom:
                        mediaQuery.padding.bottom +
                        (s.caption != null ? 132 : 84),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final n in s.mentionNames)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                              ),
                            ),
                            child: Text(
                              '@$n',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                if (s.audioPath != null && s.audioName != null && !isReplying)
                  Positioned(
                    left: 14,
                    top: mediaQuery.padding.top + 104,
                    child: IgnorePointer(
                      child: StatusAudioChip(name: s.audioName!),
                    ),
                  ),
                // 7. Top: progress bars and header
                Positioned(
                  top: mediaQuery.padding.top + 6,
                  left: 10,
                  right: 10,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: AnimatedBuilder(
                                  animation: _progress,
                                  builder: (_, _) => ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: i < _index
                                          ? 1
                                          : (i == _index ? _progress.value : 0),
                                      minHeight: 2.5,
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.34,
                                      ),
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          IconButton(
                            onPressed: _close,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Ionicons.chevronBack,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                          Avatar(name: name, photoPath: photo, size: 38),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15.5,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black38,
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.archived != null
                                            ? 'Archived · ${chatListStamp(s.createdAt)}'
                                            : chatListStamp(s.createdAt),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black38,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (s.closeFriends) ...const [
                                      Text(
                                        '  ·  ',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      Icon(
                                        Icons.star_rounded,
                                        size: 14,
                                        color: Color(0xFF22C55E),
                                      ),
                                      SizedBox(width: 2),
                                      Text(
                                        'Close friends',
                                        style: TextStyle(
                                          color: Color(0xFF22C55E),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black38,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    // A reshare of someone's status: repeat icon + "Reshared".
                                    if (s.resharedFrom != null) ...const [
                                      Text(
                                        '  ·  ',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      Icon(
                                        Icons.repeat_rounded,
                                        size: 14,
                                        color: Colors.white70,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black38,
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                      SizedBox(width: 3),
                                      Text(
                                        'Reshared',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black38,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (widget.archived == null)
                            _Menu(
                              item: s,
                              mine: _isMine,
                              ownerName: name,
                              onAction: (action) =>
                                  _menuAction(context, action, s),
                              onPause: _setPaused,
                              onDeleted: () {
                                if (items.length == 1) _close();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 8. Bottom: scrubber, caption, views (owner) or transparent Composer / Reply bar
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (s.isVideo &&
                            _video != null &&
                            _video!.value.isInitialized &&
                            !isReplying)
                          _VideoSeeker(
                            controller: _video!,
                            onStart: _seekStart,
                            onChanged: _seekUpdate,
                            onEnd: _seekEnd,
                          ),
                        if (!s.isText &&
                            !s.isVoice &&
                            s.caption != null &&
                            s.caption!.trim().isNotEmpty &&
                            !isReplying) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                            child: Text(
                              s.caption!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w500,
                                height: 1.3,
                                shadows: [
                                  Shadow(color: Colors.black54, blurRadius: 8),
                                ],
                              ),
                            ),
                          ),
                          Container(
                            height: 0.5,
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ],
                        if (widget.archived != null)
                          Padding(
                            padding: const EdgeInsets.all(Gap.md),
                            child: TextButton.icon(
                              onPressed: () =>
                                  showStatusInsightsSheet(context, s),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white70,
                              ),
                              icon: const Icon(
                                Icons.insights_rounded,
                                size: 18,
                              ),
                              label: Text(
                                '${s.viewCount ?? 0} ${(s.viewCount ?? 0) == 1 ? 'view' : 'views'} · Insights',
                              ),
                            ),
                          )
                        else if (_isMine)
                          _ViewsButton(
                            item: s,
                            onTap: () => _showViews(s),
                            onInsights: () => _showInsights(s),
                            prominent: ref.watch(brandProvider).isBusiness,
                            // No reshare button on my own status: people
                            // cannot reshare their own updates.
                          )
                        else
                          _ReplyBar(
                            item: s,
                            chatId: _replyChatOwner == s.ownerId
                                ? _replyChatId
                                : null,
                            isReplying: isReplying,
                            controller: _reply,
                            focus: _replyFocus,
                            ownerName: name,
                            onOpenReply: _openReplyComposer,
                            onCloseReply: _closeReplyComposer,
                            onBurst: _triggerBurst,
                            onReshare: () => _handleReshare(context, ref, s),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Save / Forward from the menu (only offered when the owner allows
  /// resharing, or for my own status).
  Future<void> _menuAction(
    BuildContext context,
    String action,
    StatusItem s,
  ) async {
    _setPaused(true);
    try {
      switch (action) {
        case 'save':
          await StatusActions.save(context, ref, s);
        case 'forward':
          await StatusActions.forward(context, ref, s);
      }
    } finally {
      if (mounted) _setPaused(false);
    }
  }

  Future<void> _handleReshare(
    BuildContext context,
    WidgetRef ref,
    StatusItem s,
  ) async {
    // My own status can't be reshared (the button is hidden; this guards
    // any other path).
    if (s.ownerId == ref.read(currentUidProvider)) return;
    // Nothing is posted from here: the reshare opens the same preview as a
    // new status (caption editable), so a stray tap never reposts it.
    _setPaused(true);
    try {
      if (await blockIfCompanion(context, 'reshare status updates')) return;
      if (!context.mounted) return;
      final nav = Navigator.of(context, rootNavigator: true);
      switch (s.type) {
        case StatusType.image || StatusType.video:
          final path = s.mediaPath;
          if (path == null) return;
          final file = await runWithProgress(
            context,
            () => ref.read(mediaServiceProvider).download(path),
            label: 'Preparing...',
          );
          if (file == null || !context.mounted) return;
          await nav.push(
            MaterialPageRoute<void>(
              builder: (_) => StatusMediaComposer(
                file: file,
                isVideo: s.isVideo,
                initialCaption: s.caption,
                resharedFrom: s.id,
              ),
            ),
          );
        case StatusType.text:
          await nav.push(
            MaterialPageRoute<void>(
              builder: (_) => StatusComposerScreen(
                initialText: s.text,
                initialBackground: s.backgroundColor,
                resharedFrom: s.id,
              ),
            ),
          );
        case StatusType.voice:
          final path = s.mediaPath;
          if (path == null) return;
          final ok = await confirm(
            context,
            title: 'Reshare this voice status?',
            message: 'It is posted to your status for your contacts.',
            confirmLabel: 'Reshare',
          );
          if (!ok || !context.mounted) return;
          final file = await runWithProgress(
            context,
            () => ref.read(mediaServiceProvider).download(path),
            label: 'Preparing...',
          );
          if (file == null) return;
          ref
              .read(statusUploadsProvider.notifier)
              .postVoice(
                file: file,
                durationMs: s.durationMs ?? 15000,
                backgroundColor: s.backgroundColor ?? kStatusColours.first.bg,
                resharedFrom: s.id,
              );
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    } finally {
      if (mounted) _setPaused(false);
    }
  }

  Future<void> _showViews(StatusItem s) async {
    _setPaused(true);
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => StatusViewersSheet(item: s),
    );
    if (mounted) _setPaused(false);
  }
}

/// Floating emoji burst shown when a user taps a quick reaction or heart.
class _ReactionBurst extends StatefulWidget {
  const _ReactionBurst({super.key, required this.emoji});
  final String emoji;

  @override
  State<_ReactionBurst> createState() => _ReactionBurstState();
}

class _ReactionBurstState extends State<_ReactionBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = _c.value;
          final scale = t < 0.25
              ? Curves.easeOutBack.transform(t / 0.25) * 1.15
              : 1.15 - ((t - 0.25) * 0.25);
          final opacity = t < 0.65 ? 1.0 : (1.0 - (t - 0.65) / 0.35);
          final dy = -60.0 * Curves.easeOut.transform(t);
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale.clamp(0.0, 2.0),
              child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
            ),
          );
        },
        child: Text(widget.emoji, style: const TextStyle(fontSize: 78)),
      ),
    ),
  );
}

/// Scrubber for video statuses.
class _VideoSeeker extends StatefulWidget {
  const _VideoSeeker({
    required this.controller,
    required this.onStart,
    required this.onChanged,
    required this.onEnd,
  });

  final VideoPlayerController controller;
  final VoidCallback onStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onEnd;

  @override
  State<_VideoSeeker> createState() => _VideoSeekerState();
}

class _VideoSeekerState extends State<_VideoSeeker> {
  double? _drag;

  String _t(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: widget.controller,
        builder: (_, v, _) {
          final total = v.duration;
          final ms = total.inMilliseconds;
          final ratio =
              _drag ??
              (ms <= 0
                  ? 0.0
                  : (v.position.inMilliseconds / ms).clamp(0.0, 1.0));
          final shown = Duration(milliseconds: (ms * ratio).round());
          return Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.xs),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    _t(shown),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) {
                      double at(Offset p) =>
                          (p.dx / box.maxWidth).clamp(0.0, 1.0);
                      void start(Offset p) {
                        widget.onStart();
                        setState(() => _drag = at(p));
                        widget.onChanged(_drag!);
                      }

                      void move(Offset p) {
                        setState(() => _drag = at(p));
                        widget.onChanged(_drag!);
                      }

                      void end() {
                        final r = _drag ?? ratio;
                        setState(() => _drag = null);
                        widget.onEnd(r);
                      }

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (d) => start(d.localPosition),
                        onHorizontalDragUpdate: (d) => move(d.localPosition),
                        onHorizontalDragEnd: (_) => end(),
                        onHorizontalDragCancel: end,
                        onTapDown: (d) => start(d.localPosition),
                        onTapUp: (_) => end(),
                        onTapCancel: () {
                          if (_drag != null) end();
                        },
                        child: SizedBox(
                          height: 32,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: Colors.white30,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              FractionallySizedBox(
                                widthFactor: ratio,
                                child: Container(
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                              Positioned(
                                left:
                                    (box.maxWidth * ratio) -
                                    (_drag != null ? 9 : 6),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  width: _drag != null ? 18 : 12,
                                  height: _drag != null ? 18 : 12,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black38,
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    _t(total),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _Content extends StatelessWidget {
  const _Content({required this.item, required this.video});

  final StatusItem item;
  final VideoPlayerController? video;

  @override
  Widget build(BuildContext context) {
    if (item.isText) {
      final fg = Color(item.textColor ?? 0xFFFFFFFF);
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(item.backgroundColor ?? kStatusColours.first.bg),
              const Color(0xFF0A1A2E),
            ],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(Gap.xl),
        child: Text(
          item.text ?? '',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: fg,
            fontSize: 28,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    if (item.isVoice) {
      return Container(
        color: Color(item.backgroundColor ?? kStatusColours.first.bg),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.mic_rounded,
                color: Colors.white,
                size: 64,
              ),
            ),
            Gap.h16,
            Text(
              durationLabel(item.showFor),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            Gap.h4,
            const Text('Voice status', style: TextStyle(color: Colors.white70)),
          ],
        ),
      );
    }
    if (item.isVideo) {
      final v = video;
      if (v == null || !v.value.isInitialized) {
        // The video's picture while it opens, not a black screen.
        return Stack(
          fit: StackFit.expand,
          children: [
            StatusVideoThumb(item: item, fit: BoxFit.contain),
            const Center(
              child: CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ],
        );
      }
      return Center(
        child: AspectRatio(
          aspectRatio: v.value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(v),
              if (item.overlayPath != null)
                IgnorePointer(
                  child: StorageImage(item.overlayPath!, fit: BoxFit.fill),
                ),
            ],
          ),
        ),
      );
    }
    return item.mediaPath == null
        ? const SizedBox()
        : StorageImage(item.mediaPath!, fit: BoxFit.contain);
  }
}

/// Round play/pause button in the middle of a video status. Faint while
/// playing, solid while paused.
class _CentrePause extends StatelessWidget {
  const _CentrePause({required this.paused, required this.onTap});
  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: paused ? 'Play' : 'Pause',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: paused ? 1 : 0.55,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.38),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.5),
              width: 1.2,
            ),
          ),
          child: Icon(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            color: Colors.white,
            size: 38,
          ),
        ),
      ),
    ),
  );
}

class _Menu extends ConsumerWidget {
  const _Menu({
    required this.item,
    required this.mine,
    required this.ownerName,
    required this.onPause,
    required this.onDeleted,
    required this.onAction,
  });
  final StatusItem item;
  final bool mine;
  final String ownerName;
  final void Function(bool paused) onPause;
  final VoidCallback onDeleted;

  /// save | forward (handled by the viewer, which owns the pause state).
  final Future<void> Function(String action) onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Kept live so the menu shows the right "notifications" item.
    final alerts =
        !mine && (ref.watch(statusAlertsProvider(item.ownerId)).value ?? false);
    return GlassMenuButton<String>(
      icon: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.5),
            width: 1.2,
          ),
        ),
        child: const Icon(
          Icons.more_horiz_rounded,
          color: Colors.white,
          size: 20,
        ),
      ),
      onOpened: () => onPause(true),
      onCanceled: () => onPause(false),
      onSelected: (v) async {
        final repo = ref.read(statusRepositoryProvider);
        final uid = ref.read(currentUidProvider)!;
        switch (v) {
          case 'caption':
            final text = await promptText(
              context,
              title: 'Edit caption',
              initial: item.caption,
              hint: 'Add a caption…',
              maxLength: 700,
            );
            if (text != null && context.mounted) {
              await runWithProgress(
                context,
                () => repo.updateCaption(item.id, text),
              );
            }
          case 'delete':
            final ok = await confirm(
              context,
              title: 'Delete status',
              message: 'Are you sure you want to delete this status? This cannot be undone.',
              confirmLabel: 'Delete',
              destructive: true,
            );
            if (ok && context.mounted) {
              onDeleted();
              await runWithProgress(context, () => repo.delete(item));
            }
          case 'mute':
            final ok = await confirm(
              context,
              title: 'Hide updates',
              message: "Stop seeing $ownerName's status updates?",
              confirmLabel: 'Hide',
            );
            if (ok) {
              await repo.setMuted(uid, item.ownerId, true);
              if (context.mounted) context.pop();
            }
          case 'report':
            await showReportSheet(context, ref, reportedId: item.ownerId);
          case 'save' || 'forward':
            await onAction(v);
          case 'notify':
            final on = alerts;
            await repo.setStatusAlerts(item.ownerId, uid, !on);
            if (context.mounted) {
              showSnack(
                context,
                on
                    ? "You won't be notified about $ownerName's updates"
                    : "You'll be notified when $ownerName posts",
              );
            }
        }
        onPause(false);
      },
      items: () => [
        // The owner allows resharing (or it is mine): save and forward it.
        // Photos and videos (the gallery takes no audio).
        if ((mine || item.allowReshare) &&
            (item.type == StatusType.image || item.isVideo) &&
            item.mediaPath != null)
          const GlassMenuItem('save', 'Save', icon: Ionicons.downloadOutline),
        if (mine || item.allowReshare)
          const GlassMenuItem(
            'forward',
            'Forward',
            icon: Ionicons.arrowRedoOutline,
          ),
        if (!mine)
          GlassMenuItem(
            'notify',
            alerts ? 'Turn off notifications' : 'Get notifications',
            icon: alerts
                ? Ionicons.notificationsOffOutline
                : Ionicons.notificationsOutline,
          ),
        if (mine && !item.isText && !ref.read(isCompanionProvider))
          const GlassMenuItem(
            'caption',
            'Edit caption',
            icon: Ionicons.createOutline,
          ),
        if (mine && !ref.read(isCompanionProvider))
          const GlassMenuItem(
            'delete',
            'Delete',
            icon: Ionicons.trashOutline,
            destructive: true,
          ),
        if (!mine)
          GlassMenuItem(
            'mute',
            'Hide $ownerName',
            icon: Ionicons.eyeOffOutline,
          ),
        if (!mine)
          const GlassMenuItem(
            'report',
            'Report',
            icon: Ionicons.warningOutline,
            destructive: true,
          ),
      ],
    );
  }
}

class _ViewsButton extends ConsumerWidget {
  const _ViewsButton({
    required this.item,
    required this.onTap,
    this.onInsights,
    this.prominent = false,
  });
  final StatusItem item;
  final VoidCallback onTap;
  final VoidCallback? onInsights;

  /// Business accounts: Insights is a labelled button, not just an icon.
  final bool prominent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(statusViewsProvider(item.id)).value?.length ?? 0;
    final likes =
        ref
            .watch(statusReactionsProvider(item.id))
            .value
            ?.where((r) => r.liked || r.emoji != null)
            .length ??
        0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (onInsights != null && !prominent)
            IconButton(
              tooltip: 'Insights',
              onPressed: onInsights,
              icon: const Icon(Icons.insights_rounded, color: Colors.white),
            ),
          Expanded(
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: onTap,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.keyboard_arrow_up),
                    label: Text(
                      '$views ${views == 1 ? 'view' : 'views'}${likes > 0 ? '  ·  ♥ $likes' : ''}',
                    ),
                  ),
                  if (prominent && onInsights != null)
                    FilledButton.tonalIcon(
                      onPressed: onInsights,
                      icon: const Icon(Icons.insights_rounded, size: 18),
                      label: const Text('Insights'),
                    ),
                ],
              ),
            ),
          ),
          // Keeps the views label centred opposite the Insights icon.
          if (onInsights != null && !prominent) const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// Circular glass reshare button using Ionicons.repeat.
class _ReshareButton extends StatelessWidget {
  const _ReshareButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 0.8,
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(Ionicons.repeat, color: Colors.white, size: 22),
    ),
  );
}

final statusViewsProvider = StreamProvider.autoDispose
    .family<List<StatusView>, String>(
      (ref, id) => ref.watch(statusRepositoryProvider).watchViews(id),
    );

/// Who reshared a status of mine (repeat icon in the viewers list).
final statusResharesProvider = StreamProvider.autoDispose
    .family<Set<String>, String>(
      (ref, id) => ref.watch(statusRepositoryProvider).watchReshares(id),
    );
final statusReactionsProvider = StreamProvider.autoDispose
    .family<List<StatusReaction>, String>(
      (ref, id) => ref.watch(statusRepositoryProvider).watchReactions(id),
    );
final _myReactionProvider = StreamProvider.autoDispose
    .family<StatusReaction?, String>((ref, id) {
      final uid = ref.watch(currentUidProvider);
      if (uid == null) return Stream.value(null);
      return ref.watch(statusRepositoryProvider).watchMyReaction(id, uid);
    });

class StatusViewersSheet extends ConsumerWidget {
  const StatusViewersSheet({super.key, required this.item});

  final StatusItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(statusViewsProvider(item.id)).value ?? const [];
    final reshared =
        ref.watch(statusResharesProvider(item.id)).value ?? const <String>{};
    final liked = {
      for (final r
          in ref.watch(statusReactionsProvider(item.id)).value ??
              const <StatusReaction>[])
        r.uid,
    };
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.5,
        child: Column(
          children: [
            Text(
              'Viewed by ${views.length}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Gap.h8,
            Expanded(
              child: views.isEmpty
                  ? const Center(child: Text('No views yet'))
                  : ListView(
                      children: [
                        for (final v in views)
                          Consumer(
                            builder: (context, ref, _) {
                              final name = ref.watch(
                                displayNameProvider(v.viewerUid),
                              );
                              final photo = ref
                                  .watch(userProfileProvider(v.viewerUid))
                                  .value
                                  ?.photoPath;
                              return ListTile(
                                leading: Avatar(
                                  name: name,
                                  photoPath: photo,
                                  size: 40,
                                ),
                                title: Text(
                                  name.isEmpty
                                      ? (v.viewerName ?? 'Contact')
                                      : name,
                                ),
                                // Reshared it: the repeat icon right before
                                // the time they viewed it.
                                subtitle: Row(
                                  children: [
                                    if (reshared.contains(v.viewerUid)) ...[
                                      Tooltip(
                                        message: 'Reshared your status',
                                        child: Icon(
                                          Ionicons.repeat,
                                          size: 15,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Text(chatListStamp(v.viewedAt)),
                                  ],
                                ),
                                trailing: liked.contains(v.viewerUid)
                                    ? const Icon(
                                        Icons.favorite,
                                        color: Color(0xFFF43F5E),
                                      )
                                    : null,
                              );
                            },
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// Inline quick reactions shown inside the Reply pill (keyboard closed).
const _kInlineQuickEmojis = ['😍', '😂', '😮'];

// Full 2x4 quick reactions shown in the blurred "Tap to send" overlay.
const _kOverlayEmojis = ['😍', '😂', '😮', '😢', '🙏', '👏', '🎉', '💯'];

// Built-in stickers (2x3 grid in the Stickers tab).
const _kStickers = ['🥹', '🤩', '😭', '🤣', '🥳', '🔥'];

class _ReplyBar extends ConsumerStatefulWidget {
  const _ReplyBar({
    required this.item,
    required this.chatId,
    required this.isReplying,
    required this.controller,
    required this.focus,
    required this.ownerName,
    required this.onOpenReply,
    required this.onCloseReply,
    required this.onBurst,
    required this.onReshare,
  });

  final StatusItem item;
  final String? chatId;
  final bool isReplying;
  final TextEditingController controller;
  final FocusNode focus;
  final String ownerName;
  final VoidCallback onOpenReply;
  final VoidCallback onCloseReply;
  final ValueChanged<String> onBurst;
  final VoidCallback onReshare;

  @override
  ConsumerState<_ReplyBar> createState() => _ReplyBarState();
}

class _ReplyBarState extends ConsumerState<_ReplyBar> {
  int _activeTab = 0; // 0 = Emoji, 1 = Stickers

  /// The status's picture for the reply (see statusReplyThumb), made while
  /// the status is on screen so sending a reply does not wait for it.
  Future<String?>? _thumb;
  String? _thumbFor;
  String? _thumbValue;

  Future<String?> _thumbOf(StatusItem s) {
    if (_thumbFor != s.id || _thumb == null) {
      _thumbFor = s.id;
      _thumbValue = null;
      final f = statusReplyThumb(
        s,
        cache: ref.read(statusMediaCacheProvider),
        media: ref.read(mediaServiceProvider),
      );
      _thumb = f;
      f.then((v) {
        if (mounted && _thumbFor == s.id && v != null) {
          setState(() => _thumbValue = v);
        }
      });
    }
    return _thumb!;
  }

  /// The reply snapshot, waiting briefly for the picture if it is not ready.
  Future<Map<String, dynamic>> _reply() async {
    final s = widget.item;
    final thumb = await _thumbOf(s)
        .timeout(const Duration(seconds: 3), onTimeout: () => null);
    return statusReplyWith(s, thumb);
  }

  @override
  void initState() {
    super.initState();
    _thumbOf(widget.item);
  }

  @override
  void didUpdateWidget(covariant _ReplyBar old) {
    super.didUpdateWidget(old);
    if (old.item.id != widget.item.id) _thumbOf(widget.item);
  }

  Future<void> _sendEmoji(String emoji) async {
    final me = ref.read(meProvider);
    widget.onBurst(emoji);
    try {
      // Set the emoji reaction on the status
      await ref
          .read(statusRepositoryProvider)
          .setEmoji(widget.item.id, me.uid, me.bestName, emoji);

      // Also send it as a message to the chat inbox
      final repo = ref.read(chatRepositoryProvider);
      final chatId =
          widget.chatId ?? await repo.openDirectChat(widget.item.ownerId);
      await repo.sendStatusReply(
        chatId,
        ref.read(currentUidProvider)!,
        emoji,
        await _reply(),
      );

      widget.onCloseReply();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _sendSticker(String sticker) async {
    widget.onBurst(sticker);
    try {
      final repo = ref.read(chatRepositoryProvider);
      final chatId =
          widget.chatId ?? await repo.openDirectChat(widget.item.ownerId);
      await repo.sendStatusReply(
        chatId,
        ref.read(currentUidProvider)!,
        sticker,
        await _reply(),
      );
      widget.onCloseReply();
      if (mounted) showSnack(context, 'Sticker sent');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reaction = ref.watch(_myReactionProvider(widget.item.id)).value;
    final liked = reaction?.liked ?? false;
    final myEmoji = reaction?.emoji;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── WhatsApp "Tap to send" overlay when replying ───────────────────
        if (widget.isReplying)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Tap to send',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  height: 36,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SegmentIcon(
                        icon: Icons.sentiment_satisfied_rounded,
                        selected: _activeTab == 0,
                        onTap: () => setState(() => _activeTab = 0),
                      ),
                      _SegmentIcon(
                        icon: Icons.sticky_note_2_outlined,
                        selected: _activeTab == 1,
                        onTap: () => setState(() => _activeTab = 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _activeTab == 0
                      ? Padding(
                          key: const ValueKey('emojis'),
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Wrap(
                            spacing: 28,
                            runSpacing: 20,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final e in _kOverlayEmojis)
                                GestureDetector(
                                  onTap: () => _sendEmoji(e),
                                  child: AnimatedScale(
                                    scale: myEmoji == e ? 1.18 : 1.0,
                                    duration: const Duration(milliseconds: 150),
                                    child: Text(
                                      e,
                                      style: const TextStyle(fontSize: 42),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        )
                      : Padding(
                          key: const ValueKey('stickers'),
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 14,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final s in _kStickers)
                                GestureDetector(
                                  onTap: () => _sendSticker(s),
                                  child: Container(
                                    width: 82,
                                    height: 82,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.22,
                                        ),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      s,
                                      style: const TextStyle(fontSize: 44),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),

        // ── Bottom Composer: uses your real ChatScreen Composer when open ──
        if (widget.isReplying)
          if (widget.chatId != null)
            Theme(
              data: Theme.of(context).copyWith(
                brightness: Brightness.dark,
                canvasColor: Colors.transparent,
                scaffoldBackgroundColor: Colors.transparent,
                colorScheme: Theme.of(context).colorScheme.copyWith(
                  brightness: Brightness.dark,
                  surface: Colors.transparent,
                  onSurface: Colors.white,
                  onSurfaceVariant: Colors.white70,
                ),
              ),
              child: Container(
                color: Colors.transparent,
                child: Composer(
                  chatId: widget.chatId!,
                  statusReply: statusReplyWith(
                    widget.item,
                    _thumbFor == widget.item.id ? _thumbValue : null,
                  ),
                  onSent: () {
                    widget.onCloseReply();
                    if (mounted) {
                      showSnack(context, 'Reply sent to ${widget.ownerName}');
                    }
                  },
                ),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ),
            )
        else
          // ── Closed state: Reply pill + inline emojis + Reshare + Heart ───
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: widget.onOpenReply,
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: const Color(0xFF2B2B2B).withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 0.8,
                        ),
                      ),
                      padding: const EdgeInsets.only(left: 16, right: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: widget.controller,
                              focusNode: widget.focus,
                              keyboardAppearance: Brightness.dark,
                              readOnly: false,
                              minLines: 1,
                              maxLines: 1,
                              maxLength: 4096,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                              ),
                              onTap: widget.onOpenReply,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: 'Reply',
                                hintStyle: TextStyle(
                                  color: Color(0xD9FFFFFF),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                ),
                                counterText: '',
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final e in _kInlineQuickEmojis)
                                GestureDetector(
                                  onTap: () => _sendEmoji(e),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    child: Text(
                                      e,
                                      style: TextStyle(
                                        fontSize: myEmoji == e ? 26 : 23,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Reshare button (visible only when owner enabled allowReshare)
                if (widget.item.allowReshare) ...[
                  const SizedBox(width: 8),
                  _ReshareButton(onTap: widget.onReshare),
                ],

                const SizedBox(width: 8),

                // Heart / Like button
                GestureDetector(
                  onTap: () {
                    final me = ref.read(meProvider);
                    final next = !liked;
                    if (next) widget.onBurst('❤️');
                    ref
                        .read(statusRepositoryProvider)
                        .setLiked(widget.item.id, me.uid, me.bestName, next);
                  },
                  child: Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    child: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      color: liked ? const Color(0xFFF43F5E) : Colors.white,
                      size: 29,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SegmentIcon extends StatelessWidget {
  const _SegmentIcon({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 48,
      height: 30,
      decoration: BoxDecoration(
        color: selected
            ? Colors.white.withValues(alpha: 0.24)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(15),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        color: selected ? Colors.white : Colors.white60,
        size: 20,
      ),
    ),
  );
}
