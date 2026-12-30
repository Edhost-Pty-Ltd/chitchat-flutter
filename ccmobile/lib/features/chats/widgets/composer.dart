import '../screens/document_preview_screen.dart';
import '../../../core/widgets/app_sheet.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../contacts/data/contacts_repository.dart';
import 'reminder_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/widgets/bottom_sheet_menu.dart';
import '../../../core/widgets/dialogs.dart';
import '../../business/data/business_repository.dart';
import '../../media/screens/camera_screen.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../data/presence_service.dart';
import '../data/quick_replies.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../providers/drafts.dart';
import '../providers/voice_playback.dart';
import '../../gifs/domain/gif.dart';
import '../../gifs/widgets/gif_picker.dart';
import '../../stickers/widgets/sticker_panel.dart';
import '../../stickers/widgets/sticker_view.dart';
import '../../stickers/data/sticker_cache.dart';
import '../../stickers/data/sticker_repository.dart';
import 'poll_sheet.dart';
import '../../stickers/domain/sticker.dart';
import 'voice_note.dart' show WaveformPainter;
import 'task_list.dart'
    show looksLikeTaskList, openTaskListEditor, parseTaskText;
import '../screens/location_picker_screen.dart';
import '../data/live_location.dart';
import '../../sharing/incoming_share.dart' show donateConversation;
import '../../status/screens/status_composer_screen.dart'
    show ChatMediaTarget, StatusPick;
import '../../status/screens/status_picker_screen.dart'
    show openChatMediaEditor, openChatMediaPicker;

/// Reply / edit state shared between the message list and the composer.
class ComposerTarget {
  const ComposerTarget({this.replyTo, this.editing});
  final ChatMessage? replyTo;
  final ChatMessage? editing;
}

class ComposerController extends Notifier<ComposerTarget> {
  ComposerController(this.chatId);
  final String chatId;
  @override
  ComposerTarget build() => const ComposerTarget();
  void reply(ChatMessage m) => state = ComposerTarget(replyTo: m);
  void edit(ChatMessage m) => state = ComposerTarget(editing: m);
  void clear() => state = const ComposerTarget();
}

final composerProvider =
    NotifierProvider.family<ComposerController, ComposerTarget, String>(
      ComposerController.new,
    );

class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    required this.chatId,
    required this.onSent,
    this.statusReply,
  });
  final String chatId;
  final VoidCallback onSent;

  /// When replying to a status, this contains the status metadata to attach to messages.
  final Map<String, dynamic>? statusReply;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _emoji = false;

  /// The sticker panel open in place of the keyboard (phones).
  bool _stickers = false;

  /// The "+" grid open in place of the keyboard (WhatsApp).
  bool _attachOpen = false;

  /// Anchors the desktop attach popover above the "+" button.
  final _plusKey = GlobalKey();

  /// Anchors the desktop emoji popover above the emoji button.
  final _emojiKey = GlobalKey();
  Timer? _typingTimer;
  bool _typing = false;

  // Voice recording.
  final _recorder = AudioRecorder();
  bool _recording = false;
  DateTime? _recordStart;

  /// Slid up while holding: keeps recording after the finger lifts.
  bool _locked = false;

  /// Live bars for the recording panel (repaints without a rebuild).
  final _live = ValueNotifier<List<double>>(const []);

  /// How far the finger has slid left (for "slide to cancel").
  final _slide = ValueNotifier<double>(0);

  /// How far up towards the lock (0..1), for the lock hint above the mic.
  final _lift = ValueNotifier<double>(0);

  // The finger on the mic: recording starts on touch (no long press), a
  // swipe up locks, left cancels, lifting sends; a quick tap goes hands-free.
  bool _holding = false;
  bool _lockRequested = false;
  bool _moved = false;
  DateTime? _pressAt;
  Offset? _pressOrigin;
  double _smoothed = 0;
  Timer? _maxTimer;
  static const _maxVoice = Duration(minutes: 15);
  final List<double> _levels = [];
  StreamSubscription<Amplitude>? _ampSub;

  // Pause / resume (hands-free recording, WhatsApp): each run between pauses
  // is its own file; Send joins them (VideoEdit.concatAudio).
  final List<String> _segments = [];
  Duration _recordedBefore = Duration.zero;
  DateTime? _segmentStart;
  bool _paused = false;

  /// Send as "view once": the recipient can play it one time.
  bool _viewOnce = false;

  /// Plays back what was recorded so far while paused.
  final _preview = AudioPlayer();

  /// Recording start / cancel and "sent" sounds (WhatsApp).
  static final _sfx = AudioPlayer();

  Future<void> _tone(String asset, {bool wait = false}) async {
    try {
      await _sfx.setAsset('assets/$asset');
      final done = _sfx.play();
      if (wait)
        await done.timeout(const Duration(milliseconds: 400), onTimeout: () {});
    } catch (_) {}
  }

  Timer? _draftTimer;
  bool get _drafts => widget.statusReply == null;

  Duration get _recordedTotal =>
      _recordedBefore +
      (_paused || _segmentStart == null
          ? Duration.zero
          : DateTime.now().difference(_segmentStart!));

  @override
  void initState() {
    super.initState();
    // Desktop and web: Enter sends, Shift+Enter starts a new line
    // (WhatsApp Desktop). Phones keep Enter as a new line.
    if (PlatformInfo.isCompanion) _focus.onKeyEvent = _onComposerKey;
    WidgetsBinding.instance.addObserver(this);
    // What was typed here last time and not sent (drafts).
    final draft = _drafts ? ref.read(draftsProvider)[widget.chatId] : null;
    if (draft != null) _text.text = draft;
    _text.addListener(_onChanged);
  }

  void _saveDraft() {
    _draftTimer?.cancel();
    if (!_drafts || ref.read(composerProvider(widget.chatId)).editing != null)
      return;
    ref.read(draftsProvider.notifier).save(widget.chatId, _text.text);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setTyping(false);
    _typingTimer?.cancel();
    _maxTimer?.cancel();
    if (_recordingFlag != null) _setRecordingFlag(false);
    // Keep what was typed for next time.
    if (_draftTimer?.isActive ?? false) _saveDraft();
    unawaited(_preview.dispose());
    // Explicitly stop before disposing so iOS releases the microphone even
    // when the user leaves the chat during a recording.
    unawaited(_disposeRecorder());
    _live.dispose();
    _slide.dispose();
    _lift.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_recording &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      // Hands-free: keep it, paused (WhatsApp). Holding: the finger is gone.
      if (_locked) {
        if (!_paused) unawaited(_pauseRecording());
      } else {
        unawaited(_stopRecording(send: false));
      }
    }
  }

  Future<void> _disposeRecorder() async {
    await _ampSub?.cancel();
    _ampSub = null;
    String? path;
    try {
      if (_recording || await _recorder.isRecording()) {
        path = await _recorder.stop();
      }
    } catch (_) {}
    for (final p in [?path, ..._segments]) {
      try {
        await File(p).delete();
      } catch (_) {}
    }
    _segments.clear();
    await _recorder.dispose().catchError((_) {});
  }

  void _onChanged() {
    setState(() {});
    if (_drafts) {
      _draftTimer?.cancel();
      _draftTimer = Timer(const Duration(milliseconds: 400), _saveDraft);
    }
    if (_text.text.isEmpty) {
      _setTyping(false);
      return;
    }
    if (!_typing) _setTyping(true);
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 4), () => _setTyping(false));
  }

  void _setTyping(bool value) {
    final uid = ref.read(currentUidProvider);
    if (uid == null || _typing == value) return;
    _typing = value;
    ref
        .read(presenceServiceProvider)
        .setTyping(widget.chatId, uid, value)
        .catchError((_) {});
  }

  KeyEventResult _onComposerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    // Shift+Enter: a new line. An input method composing text (Chinese,
    // Japanese, ...) uses Enter to confirm it.
    if (HardwareKeyboard.instance.isShiftPressed ||
        _text.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  /// Groups: who sees the next message (null = everyone). It stays set for
  /// the messages after it until changed back, so a surprise is not sent
  /// to everyone by accident.
  /// Group send mode (hidden / anonymous): chatSendModeProvider, so media
  /// queued from other screens goes the same way.
  List<String>? get _audience =>
      ref.read(chatSendModeProvider(widget.chatId)).audience;

  /// Groups: post without my name, photo or number (stays on until turned off).
  bool get _anonymous =>
      ref.read(chatSendModeProvider(widget.chatId)).anonymous;

  /// @mentions picked in this message: uid -> the name written after "@".
  final Map<String, String> _picked = {};

  /// The word being typed after "@" (groups), or null.
  String? _mentionQuery() {
    final sel = _text.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.baseOffset > _text.text.length)
      return null;
    final before = _text.text.substring(0, sel.baseOffset);
    return RegExp(r'(?:^|\s)@([^\s@]{0,30})$').firstMatch(before)?.group(1);
  }

  /// Replace "@que" before the cursor with "@Name ".
  void _insertMention(String uid, String name) {
    final sel = _text.selection;
    final before = _text.text.substring(0, sel.baseOffset);
    final after = _text.text.substring(sel.baseOffset);
    final at = before.lastIndexOf('@');
    if (at < 0) return;
    final text = '${before.substring(0, at)}@$name $after';
    _picked[uid] = name;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at + name.length + 2),
    );
  }

  /// The people still @mentioned in [text].
  List<String> _mentionsIn(String text) => [
    for (final e in _picked.entries)
      if (text.contains('@${e.value}')) e.key,
  ];

  /// The people a message from here goes to, or null for everyone: a reply
  /// to a hidden message goes to that message's audience.
  List<String>? _hiddenAudience(ComposerTarget target) {
    if (widget.statusReply != null || target.editing != null) return null;
    final parent = target.replyTo;
    if (parent != null && parent.isHidden) return parent.audience;
    final info = ref.read(chatInfoProvider(widget.chatId)).value;
    if (info == null || !info.isGroup) return null;
    return _audience;
  }

  Future<void> _pickAudience() async {
    final info = ref.read(chatInfoProvider(widget.chatId)).value;
    final me = ref.read(currentUidProvider);
    if (info == null || me == null) return;
    final others = info.members.where((u) => u != me).toList();
    final chosen = await showAppSheet<List<String>?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AudienceSheet(members: others, selected: _audience),
    );
    if (!mounted || chosen == null) return;
    // Everyone ticked: a normal message.
    ref
        .read(chatSendModeProvider(widget.chatId).notifier)
        .setAudience(chosen.length >= others.length ? null : chosen);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final uid = ref.read(currentUidProvider)!;
    final target = ref.read(composerProvider(widget.chatId));
    final repo = ref.read(chatRepositoryProvider);
    final hidden = _hiddenAudience(target);
    final mentions = _mentionsIn(text);
    _picked.clear();
    _text.clear();
    _draftTimer?.cancel();
    if (_drafts) ref.read(draftsProvider.notifier).clear(widget.chatId);
    _setTyping(false);
    ref.read(composerProvider(widget.chatId).notifier).clear();
    try {
      if (target.editing != null) {
        await repo.edit(widget.chatId, target.editing!.id, text);
      } else {
        // Not awaited on purpose: offline writes resolve only when synced,
        // the bubble shows a clock until then.
        if (widget.statusReply != null) {
          // Replying to a status
          unawaited(
            repo
                .sendStatusReply(widget.chatId, uid, text, widget.statusReply!)
                .catchError((Object e) {
                  if (mounted) showError(context, e);
                }),
          );
        } else if (_anonymous &&
            hidden == null &&
            ref.read(chatInfoProvider(widget.chatId)).value?.isGroup == true) {
          // No name, photo or number (anonymous.service.ts); needs a connection.
          unawaited(
            repo
                .sendAnonymous(widget.chatId, text, replyTo: target.replyTo)
                .catchError((Object e) {
                  if (mounted) {
                    _text.text = text;
                    showError(context, e);
                  }
                }),
          );
        } else if (hidden != null) {
          // Only the chosen members (and replies to a hidden message).
          unawaited(
            repo
                .sendHidden(
                  widget.chatId,
                  uid,
                  text,
                  audience: hidden,
                  replyTo: target.replyTo,
                  mentions: mentions,
                )
                .catchError((Object e) {
                  if (mounted) showError(context, e);
                }),
          );
        } else {
          // Regular message or reply to another message
          unawaited(
            repo
                .sendText(
                  widget.chatId,
                  uid,
                  text,
                  replyTo: target.replyTo,
                  mentions: mentions,
                )
                .catchError((Object e) {
                  if (mounted) showError(context, e);
                }),
          );
          // Donate so iOS learns this contact and shows them in the share sheet.
          _donateContact();
        }
        widget.onSent();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// iOS share sheet people row (WhatsApp-style): this chat, with the
  /// saved name, phone number and photo (incoming_share.dart).
  void _donateContact() {
    final info = ref.read(chatInfoProvider(widget.chatId)).value;
    final me = ref.read(currentUidProvider);
    if (info == null || me == null) return;
    if (info.isGroup) {
      unawaited(
        donateConversation(
          conversationId: widget.chatId,
          name: info.groupName ?? 'Group',
          isGroup: true,
          avatarPath: info.groupPhotoPath,
        ),
      );
      return;
    }
    final other = info.otherMember(me);
    if (other == null) return;
    final profile = ref.read(userProfileProvider(other)).value;
    unawaited(
      donateConversation(
        conversationId: widget.chatId,
        name: ref.read(displayNameProvider(other)),
        phone: profile?.phoneNumber,
        uid: other,
        avatarPath: profile?.photoPath,
      ),
    );
  }

  /// The chat's name for "To …" on the preview screens.
  String _chatTitle() {
    final info = ref.read(chatInfoProvider(widget.chatId)).value;
    final me = ref.read(currentUidProvider);
    final other = info == null || info.isGroup
        ? null
        : info.otherMember(me ?? '');
    if (info == null) return 'Chat';
    if (info.isGroup) return info.groupName ?? 'Group';
    return other == null ? 'Chat' : ref.read(displayNameProvider(other));
  }

  // ── Attachments ──
  List<SheetTile<String>> _attachTiles() {
    final brand = ref.read(brandProvider);
    const grey = Color(0xFFE5E5EA);
    const yellow = Color(0xFFFACC15);
    const teal = Color(0xFF2DD4BF);
    const orange = Color(0xFFF59E0B);
    // Desktop (WhatsApp for Mac): no camera plugin on the computer, and the
    // labels it uses.
    final desk = PlatformInfo.isDesktop;
    final tiles = [
      if (!desk)
        SheetTile(
          value: 'camera',
          icon: Ionicons.camera,
          label: 'Camera',
          colour: grey,
        ),
      SheetTile(
        value: 'gallery',
        icon: Ionicons.images,
        label: desk ? 'Photos and videos' : 'Photos',
        colour: AppColors.blue,
      ),
      SheetTile(
        value: 'file',
        icon: Ionicons.document,
        label: desk ? 'File' : 'Document',
        colour: AppColors.blue,
      ),
      SheetTile(
        value: 'location',
        icon: Ionicons.location,
        label: 'Location',
        colour: AppColors.success,
      ),
      // Phones pick from their phone book; web and desktop from the phone's
      // synced ChitChat contacts.
      if (!kIsWeb || PlatformInfo.isCompanion)
        SheetTile(
          value: 'contact',
          icon: Ionicons.person,
          label: 'Contact',
          colour: grey,
        ),
      if (brand.features.catalog)
        SheetTile(
          value: 'catalog',
          icon: Ionicons.storefront,
          label: 'Catalog',
          colour: grey,
        ),
      if (brand.isBusiness)
        SheetTile(
          value: 'quick',
          icon: Ionicons.flash,
          label: 'Quick replies',
          colour: yellow,
        ),
      SheetTile(
        value: 'poll',
        icon: Ionicons.statsChart,
        label: 'Poll',
        colour: orange,
      ),
      SheetTile(
        value: 'reminder',
        icon: Ionicons.alarm,
        label: 'Reminder',
        colour: const Color(0xFF8B5CF6),
      ),
      SheetTile(
        value: 'tasks',
        icon: Ionicons.checkboxOutline,
        label: 'Task list',
        colour: AppColors.success,
      ),
      if (brand.isBusiness)
        SheetTile(
          value: 'event',
          icon: Ionicons.calendar,
          label: 'Event',
          colour: AppColors.danger,
        ),
      if (brand.isBusiness)
        SheetTile(
          value: 'payment',
          icon: Ionicons.cash,
          label: 'Payment request',
          colour: teal,
        ),
    ];
    // Hidden or anonymous: only what can go privately (photos, videos,
    // documents; voice notes from the mic). The rest would reach everyone.
    final target = ref.read(composerProvider(widget.chatId));
    final private = _anonymous || _hiddenAudience(target) != null;
    return private
        ? tiles
              .where(
                (t) => const {'camera', 'gallery', 'file'}.contains(t.value),
              )
              .toList()
        : tiles;
  }

  /// "+": open/close the inline grid. [direct] runs one action straight away.
  /// Length of an audio file picked as a document, so its bubble shows the
  /// time before it is played. Null for other files or when it cannot be read.
  Future<int?> _audioFileLength(File f) async {
    if (!(lookupMimeType(f.path) ?? '').startsWith('audio/')) return null;
    final probe = AudioPlayer();
    try {
      final d = await probe
          .setFilePath(f.path)
          .timeout(const Duration(seconds: 4));
      return d?.inMilliseconds;
    } catch (_) {
      return null;
    } finally {
      unawaited(probe.dispose());
    }
  }

  /// Phones: the panel opens where the keyboard was; desktop: a sheet.
  Future<void> _toggleStickers() async {
    if (usesModalSheets(context)) {
      final picked = await showAppSheet<Sticker>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SizedBox(
          height: 460,
          child: StickerPanel(onPick: (s) => Navigator.of(ctx).pop(s)),
        ),
      );
      if (picked != null) await _sendSticker(picked);
      return;
    }
    setState(() {
      _stickers = !_stickers;
      _emoji = false;
      _attachOpen = false;
    });
    _stickers ? _focus.unfocus() : _focus.requestFocus();
  }

  /// GIF picker (Tenor) in a sheet; the chosen GIF is sent at once.
  Future<void> _pickGif() async {
    final picked = await showAppSheet<Gif>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: (MediaQuery.sizeOf(ctx).height * 0.7).clamp(320.0, 560.0),
        child: GifPicker(onPick: (g) => Navigator.of(ctx).pop(g)),
      ),
    );
    final uid = ref.read(currentUidProvider);
    if (picked == null || uid == null) return;
    try {
      // Not awaited: like other messages, it is queued when offline.
      unawaited(
        ref
            .read(chatRepositoryProvider)
            .sendGif(widget.chatId, uid, picked.toMessageMap())
            .catchError((Object e) {
              if (mounted) showError(context, e);
            }),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _sendSticker(Sticker s) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    if (_stickers) setState(() => _stickers = false);
    try {
      // Not awaited: like other messages, it is queued when offline.
      unawaited(
        ref
            .read(chatRepositoryProvider)
            .sendSticker(widget.chatId, uid, s.toMessageMap())
            .catchError((Object e) {
              if (mounted) showError(context, e);
            }),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _attach({String? direct}) async {
    if (direct == null && usesModalSheets(context)) {
      final v = await _showAttachPopover();
      if (v != null && mounted) await _attach(direct: v);
      return;
    }
    if (direct == null) {
      setState(() {
        _attachOpen = !_attachOpen;
        _emoji = false;
        _stickers = false;
      });
      _attachOpen ? _focus.unfocus() : _focus.requestFocus();
      return;
    }
    if (_attachOpen) setState(() => _attachOpen = false);
    final choice = direct;
    if (!mounted) return;
    final queue = ref.read(uploadQueueProvider.notifier);
    final reply = ref.read(composerProvider(widget.chatId)).replyTo;
    final statusReply = widget.statusReply; // Pass status reply to uploads
    ref.read(composerProvider(widget.chatId).notifier).clear();
    try {
      switch (choice) {
        case 'camera':
          final got = await Navigator.of(context, rootNavigator: true)
              .push<CameraResult>(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => const CameraCaptureScreen(),
                ),
              );
          if (got != null && mounted) {
            // Several items when picked from the camera's gallery: all of
            // them in the preview first (one album when sent).
            await _previewMedia(
              [
                for (final m in [
                  (file: got.file, isVideo: got.isVideo),
                  ...got.more,
                ])
                  (file: m.file, isVideo: m.isVideo, length: null),
              ],
              reply,
              statusReply,
            );
          }
        case 'gallery':
          // Windows / Linux: no photo library plugin, so the system file
          // picker; like the web, the picks are sent straight away.
          if (PlatformInfo.lacksApplePlugins) {
            final picked = await FilePicker.pickFiles(type: FileType.media);
            for (final f in picked.where((f) => f.path != null).take(10)) {
              final isVideo = (lookupMimeType(f.path!) ?? '').startsWith(
                'video/',
              );
              unawaited(
                queue.enqueue(
                  chatId: widget.chatId,
                  file: File(f.path!),
                  type: isVideo ? MessageType.video : MessageType.image,
                  replyTo: reply,
                  statusReply: statusReply,
                ),
              );
            }
          } else if (kIsWeb) {
            final picked = await ImagePicker().pickMultipleMedia(limit: 10);
            for (final x in picked) {
              final isVideo = (lookupMimeType(x.path) ?? '').startsWith(
                'video/',
              );
              unawaited(
                queue.enqueue(
                  chatId: widget.chatId,
                  file: File(x.path),
                  type: isVideo ? MessageType.video : MessageType.image,
                  replyTo: reply,
                  statusReply: statusReply,
                ),
              );
            }
          } else {
            // Same grid, numbered picks and preview/editor as status (WhatsApp).
            final title = _chatTitle();
            await openChatMediaPicker(
              context,
              ChatMediaTarget(
                chatId: widget.chatId,
                title: title,
                replyTo: reply,
                statusReply: statusReply,
              ),
            );
            ref.read(composerProvider(widget.chatId).notifier).clear();
          }
        case 'video':
          final x = await ImagePicker().pickVideo(
            source: ImageSource.camera,
            maxDuration: const Duration(minutes: 3),
          );
          if (x != null && mounted)
            await _previewMedia(
              [(file: File(x.path), isVideo: true, length: null)],
              reply,
              statusReply,
            );
        case 'file':
          final files = await FilePicker.pickFiles();
          final f = files.isEmpty ? null : files.first;
          if (f?.path != null && mounted) {
            // Seen before it is sent, like photos: PDFs page by page.
            final caption = await showDocumentPreview(
              context,
              documents: [DocumentToSend(file: File(f!.path!), name: f.name)],
              recipient: _chatTitle(),
            );
            if (caption == null) break;
            final audioMs = await _audioFileLength(File(f.path!));
            unawaited(
              queue.enqueue(
                chatId: widget.chatId,
                file: File(f.path!),
                type: MessageType.file,
                fileName: f.name,
                durationMs: audioMs,
                caption: caption.isEmpty ? null : caption,
                replyTo: reply,
                statusReply: statusReply,
              ),
            );
            ref.read(composerProvider(widget.chatId).notifier).clear();
          }
        case 'location':
          // Desktop: a centred modal; phones: a full-screen page.
          const picker = LocationPickerScreen(offerLive: true);
          final picked = usesModalSheets(context)
              ? await showModalScreen<Object>(context, picker)
              : await Navigator.of(context, rootNavigator: true).push<Object>(
                  MaterialPageRoute(
                    fullscreenDialog: true,
                    builder: (_) => picker,
                  ),
                );
          final uid = ref.read(currentUidProvider)!;
          if (picked is LiveShareChoice) {
            await ref
                .read(liveLocationSharerProvider)
                .start(
                  chatId: widget.chatId,
                  uid: uid,
                  duration: picked.duration,
                  from: picked.from,
                );
          } else if (picked is PickedPlace) {
            await ref
                .read(chatRepositoryProvider)
                .sendLocation(
                  widget.chatId,
                  uid,
                  name: picked.name,
                  address: picked.address,
                  lat: picked.lat,
                  lng: picked.lng,
                );
          }
        case 'contact':
          await _shareContact();
        case 'poll':
          await _createPoll();
        case 'reminder':
          await _createReminder();
        case 'tasks':
          await openTaskListEditor(context, ref, widget.chatId);
        case 'catalog':
          await _shareCatalogItem();
        case 'quick':
          await _pickQuickReply();
        case 'event':
          await _createEvent();
        case 'payment':
          await _requestPayment();
      }
      widget.onSent();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Business quick reply: pick one of the saved replies, or manage the set.
  Future<void> _pickQuickReply() async {
    final replies = ref.read(quickRepliesProvider);
    if (replies.isEmpty) {
      await _addQuickReply();
      return;
    }
    final action = await showSheetMenu<QuickReply>(
      context,
      title: 'Quick replies',
      actions: [
        for (final q in replies)
          SheetAction(q, q.title, icon: Ionicons.flash, subtitle: q.text),
        SheetAction(
          const QuickReply(id: '', title: '', text: ''),
          'New quick reply',
          icon: Ionicons.add,
        ),
      ],
    );
    if (action == null || !mounted) return;
    if (action.id.isEmpty) {
      await _addQuickReply();
      return;
    }
    final uid = ref.read(currentUidProvider)!;
    await ref
        .read(chatRepositoryProvider)
        .sendText(widget.chatId, uid, action.text);
  }

  Future<void> _addQuickReply() async {
    final title = await promptText(
      context,
      title: 'Quick reply name',
      hint: 'e.g. Greeting',
      maxLength: 40,
    );
    if (title == null || title.isEmpty || !mounted) return;
    final text = await promptText(
      context,
      title: 'Quick reply message',
      hint: 'What gets sent',
      maxLength: 1000,
    );
    if (text == null || text.isEmpty || !mounted) return;
    await ref.read(quickRepliesProvider.notifier).add(title, text);
    if (mounted) showSnack(context, 'Quick reply saved');
  }

  /// Business event: schedule a meeting with this chat's other members.
  Future<void> _createEvent() async {
    final title = await promptText(
      context,
      title: 'Event title',
      hint: 'e.g. Site visit',
      maxLength: 200,
    );
    if (title == null || title.isEmpty || !mounted) return;
    final start = await pickDateTime(
      context,
      initial: DateTime.now().add(const Duration(hours: 1)),
    );
    if (start == null || !mounted) return;
    final uid = ref.read(currentUidProvider)!;
    final chat = await ref.read(chatRepositoryProvider).getChat(widget.chatId);
    if (!mounted) return;
    final others = (chat?.members ?? const []).where((m) => m != uid).toList();
    if (others.isEmpty) {
      showSnack(
        context,
        'There is no one else to invite in this chat.',
        error: true,
      );
      return;
    }
    await runWithProgress(
      context,
      () => ref.read(functionsApiProvider).createMeeting({
        'title': title,
        'participants': others,
        'startsAt': start.millisecondsSinceEpoch,
        'endsAt': start.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
        'type': 'online',
        'reminders': [15],
      }),
      label: 'Creating event...',
    );
  }

  /// Business payment request, sent as an order card.
  Future<void> _requestPayment() async {
    final amount = await promptText(
      context,
      title: 'Payment request amount',
      hint: 'e.g. R250',
      maxLength: 40,
    );
    if (amount == null || amount.isEmpty || !mounted) return;
    final note = await promptText(
      context,
      title: 'Note (optional)',
      maxLength: 300,
    );
    if (!mounted) return;
    await ref
        .read(chatRepositoryProvider)
        .sendPaymentRequest(
          widget.chatId,
          ref.read(currentUidProvider)!,
          amount: amount,
          note: note,
        );
  }

  /// In-app camera: photo or video comes back and goes straight to the queue.
  Future<void> _openCamera() async {
    final got = await Navigator.of(context, rootNavigator: true)
        .push<CameraResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const CameraCaptureScreen(),
          ),
        );
    if (got == null || !mounted) return;
    final reply = ref.read(composerProvider(widget.chatId)).replyTo;
    await _previewMedia(
      [
        for (final m in [(file: got.file, isVideo: got.isVideo), ...got.more])
          (file: m.file, isVideo: m.isVideo, length: null),
      ],
      reply,
      widget.statusReply,
    );
    ref.read(composerProvider(widget.chatId).notifier).clear();
    widget.onSent();
  }

  /// Photos and videos are always seen before they are sent: the same
  /// preview and editor as status (crop, draw, caption, trim), then one
  /// album when there are several.
  Future<void> _previewMedia(
    List<StatusPick> items,
    ChatMessage? reply,
    Map<String, dynamic>? statusReply,
  ) async {
    if (items.isEmpty || !mounted) return;
    final info = ref.read(chatInfoProvider(widget.chatId)).value;
    final me = ref.read(currentUidProvider);
    final other = info == null || info.isGroup
        ? null
        : info.otherMember(me ?? '');
    final title = info == null
        ? 'Chat'
        : info.isGroup
        ? (info.groupName ?? 'Group')
        : (other == null ? 'Chat' : ref.read(displayNameProvider(other)));
    await openChatMediaEditor(
      context,
      ChatMediaTarget(
        chatId: widget.chatId,
        title: title,
        replyTo: reply,
        statusReply: statusReply,
      ),
      items,
    );
  }

  /// Desktop: the attach menu as a popover above "+" (WhatsApp for Mac).
  Future<String?> _showAttachPopover() {
    final box = _plusKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero);
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, _, _) {
        final size = MediaQuery.sizeOf(ctx);
        return Stack(
          children: [
            Positioned(
              left: ((origin?.dx ?? 80) - 8).clamp(8.0, size.width - 340),
              bottom: size.height - (origin?.dy ?? size.height - 60) + 8,
              child: _AttachPopover(
                tiles: _attachTiles(),
                onPick: (v) => Navigator.of(ctx).pop(v),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(
            alignment: Alignment.bottomLeft,
            scale: Tween(begin: 0.92, end: 1.0).animate(c),
            child: child,
          ),
        );
      },
    );
  }

  /// Desktop: the emoji picker as a popover above its button (WhatsApp for
  /// Mac). Picks go in at the cursor; the popover stays open for more.
  Future<void> _showEmojiPopover() async {
    final box = _emojiKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero);
    final btnWidth = box?.size.width ?? 40;
    const width = 360.0;
    const height = 420.0;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) {
        final size = MediaQuery.sizeOf(ctx);
        final dark = Theme.of(ctx).brightness == Brightness.dark;
        final right =
            size.width - ((origin?.dx ?? size.width - 60) + btnWidth) - 4;
        return Stack(
          children: [
            Positioned(
              right: right.clamp(8.0, size.width - width - 8),
              bottom: size.height - (origin?.dy ?? size.height - 60) + 8,
              width: width,
              height: height.clamp(240.0, size.height - 80),
              child: Material(
                color: dark ? const Color(0xFF2B2B2B) : Colors.white,
                elevation: 18,
                shadowColor: Colors.black54,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: dark
                        ? const Color(0xFF3D3D3D)
                        : const Color(0xFFE5E2DE),
                  ),
                ),
                child: EmojiPicker(textEditingController: _text),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(
            alignment: Alignment.bottomRight,
            scale: Tween(begin: 0.94, end: 1.0).animate(c),
            child: child,
          ),
        );
      },
    );
    if (mounted) _focus.requestFocus();
  }

  Future<void> _shareContact() async {
    // Web and desktop: from the contacts the phone synced (ChitChat people).
    if (PlatformInfo.isCompanion) {
      final picked = await showAppSheet<AppContact>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const _PhoneContactPicker(),
      );
      if (picked == null || !mounted) return;
      await ref
          .read(chatRepositoryProvider)
          .sendContact(
            widget.chatId,
            ref.read(currentUidProvider)!,
            name: picked.name,
            phone: picked.phone,
          );
      return;
    }
    final contact = await FlutterContacts.native.showPicker(
      properties: {ContactProperty.name, ContactProperty.phone},
    );
    if (contact == null || contact.phones.isEmpty) return;
    final phone =
        toE164(contact.phones.first.number) ?? contact.phones.first.number;
    final uid = ref.read(currentUidProvider)!;
    await ref
        .read(chatRepositoryProvider)
        .sendContact(
          widget.chatId,
          uid,
          name: contact.displayName ?? phone,
          phone: phone,
        );
  }

  /// A reminder for everyone in this chat (or only me): a card in the chat,
  /// and ChitChat Calendar messages each person before it.
  Future<void> _createReminder() async {
    final isGroup =
        ref.read(inboxEntryProvider(widget.chatId)).value?.isGroup ?? false;
    final r =
        await showAppSheet<
          ({String title, String note, DateTime at, bool everyone})
        >(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => ReminderSheet(isGroup: isGroup),
        );
    if (r == null || !mounted) return;
    await ref
        .read(chatRepositoryProvider)
        .sendReminder(
          widget.chatId,
          ref.read(currentUidProvider)!,
          title: r.title,
          note: r.note,
          at: r.at,
          everyone: r.everyone,
        );
  }

  Future<void> _createPoll() async {
    final draft = await showAppSheet<PollDraft>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const PollSheet(),
    );
    if (draft == null) return;
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    try {
      if (draft.sendAt != null) {
        await repo.schedulePoll(
          widget.chatId,
          uid,
          question: draft.question,
          options: draft.options,
          multiple: draft.multiple,
          anonymous: draft.anonymous,
          ranked: draft.ranked,
          closesAt: draft.closesAt,
          sendAt: draft.sendAt!,
        );
        if (mounted)
          showSnack(context, 'Poll scheduled for ${pollWhen(draft.sendAt!)}');
        return;
      }
      await repo.sendPoll(
        widget.chatId,
        uid,
        question: draft.question,
        options: draft.options,
        multiple: draft.multiple,
        anonymous: draft.anonymous,
        ranked: draft.ranked,
        closesAt: draft.closesAt,
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _shareCatalogItem() async {
    final uid = ref.read(currentUidProvider)!;
    final item = await showAppSheet<CatalogItem>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final items = ref.watch(catalogProvider(uid)).value ?? const [];
          if (items.isEmpty) {
            return const SafeArea(
              child: Padding(
                padding: EdgeInsets.all(Gap.xl),
                child: Text(
                  'Your catalog is empty. Add products in Business > Catalog.',
                ),
              ),
            );
          }
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final i in items)
                  ListTile(
                    leading: i.imagePath == null
                        ? const CircleAvatar(
                            child: Icon(Ionicons.bagHandleOutline),
                          )
                        : StorageImage(
                            i.imagePath!,
                            width: 48,
                            height: 48,
                            borderRadius: BorderRadius.circular(8),
                          ),
                    title: Text(i.name),
                    subtitle: Text(i.price),
                    onTap: () => Navigator.pop(ctx, i),
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (item == null) return;
    await ref
        .read(chatRepositoryProvider)
        .sendCatalogItem(widget.chatId, uid, item.toMessage(uid));
  }

  // ── Voice notes ──
  static const _voiceConfig = RecordConfig(
    // Voice-grade AAC: ~4 KB/s, so notes upload fast on mobile data.
    encoder: AudioEncoder.aacLc,
    bitRate: 32000,
    sampleRate: 22050,
    numChannels: 1,
    autoGain: true,
    echoCancel: true,
    noiseSuppress: true,
  );

  /// Start recording. [locked]: hands-free (tap to start), else hold.
  Future<void> _startRecording({bool locked = false}) async {
    if (_recording) return;
    if (!await _recorder.hasPermission()) {
      if (mounted)
        showSnack(
          context,
          'Allow microphone access in Settings to record voice messages.',
          error: true,
        );
      return;
    }
    // Don't record over a voice note that is playing.
    await ref.read(voicePlaybackProvider.notifier).pause();
    _segments.clear();
    _recordedBefore = Duration.zero;
    _paused = false;
    _viewOnce = false;
    _levels.clear();
    _smoothed = 0;
    _live.value = const [];
    _slide.value = 0;
    // The start sound plays out before the mic opens (it is not recorded).
    await _tone('chat-record-start.wav', wait: true);
    await _startSegment();
    HapticFeedback.mediumImpact();
    _recordStart = DateTime.now();
    _maxTimer = Timer(_maxVoice, () => _stopRecording(send: true));
    // Lifted before the mic was ready (a tap), or swiped up already: the
    // recording carries on hands-free.
    final handsFree = locked || _lockRequested || !_holding;
    _lockRequested = false;
    setState(() {
      _recording = true;
      _locked = handsFree;
      _emoji = false;
      _stickers = false;
      _attachOpen = false;
    });
    _setRecordingFlag(true);
  }

  /// "recording audio..." for the others, refreshed while it lasts.
  Timer? _recordingFlag;
  void _setRecordingFlag(bool on) {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final presence = ref.read(presenceServiceProvider);
    _recordingFlag?.cancel();
    _recordingFlag = null;
    presence.setRecording(widget.chatId, uid, on).catchError((_) {});
    if (on) {
      _recordingFlag = Timer.periodic(const Duration(seconds: 5), (_) {
        presence.setRecording(widget.chatId, uid, true).catchError((_) {});
      });
    }
  }

  Future<void> _startSegment() async {
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(_voiceConfig, path: path);
    _segmentStart = DateTime.now();
    _ampSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 50))
        .listen((a) {
          // Speech sits around -45..-5 dBFS; spread that over the bar height.
          final v = ((a.current + 45) / 40).clamp(0.04, 1.0);
          _levels.add(v);
          // Fast attack, smooth release, so the bars move with the voice.
          _smoothed = v > _smoothed ? v : _smoothed * 0.72 + v * 0.28;
          final next = [..._live.value, _smoothed];
          _live.value = next.length > 90
              ? next.sublist(next.length - 90)
              : next;
        });
  }

  /// Pause (hands-free): the part so far is finished and can be played back.
  Future<void> _pauseRecording() async {
    if (!_recording || _paused) return;
    await _ampSub?.cancel();
    _ampSub = null;
    final path = await _recorder.stop();
    if (path != null) _segments.add(path);
    _recordedBefore += DateTime.now().difference(
      _segmentStart ?? DateTime.now(),
    );
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _paused = true);
    try {
      await _preview.setAudioSources([
        for (final p in _segments) AudioSource.file(p),
      ]);
    } catch (_) {}
  }

  /// Record on, after the part already recorded.
  Future<void> _resumeRecording() async {
    if (!_recording || !_paused) return;
    await _preview.stop();
    await _startSegment();
    HapticFeedback.selectionClick();
    if (mounted) setState(() => _paused = false);
  }

  Future<void> _togglePreview() async {
    if (_preview.playing) {
      await _preview.pause();
    } else {
      if (_preview.processingState == ProcessingState.completed)
        await _preview.seek(Duration.zero, index: 0);
      unawaited(_preview.play());
    }
    if (mounted) setState(() {});
  }

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    _maxTimer?.cancel();
    _setRecordingFlag(false);
    await _ampSub?.cancel();
    _ampSub = null;
    await _preview.stop();
    final elapsed = _recordedTotal;
    if (!_paused) {
      final path = await _recorder.stop();
      if (path != null) _segments.add(path);
    }
    final parts = [..._segments];
    _segments.clear();
    final viewOnce = _viewOnce;
    if (!mounted) return;
    setState(() {
      _recording = false;
      _locked = false;
      _paused = false;
      _viewOnce = false;
    });
    _slide.value = 0;
    void discard() {
      for (final p in parts) {
        File(p).delete().ignore();
      }
    }

    if (!send || parts.isEmpty) {
      HapticFeedback.heavyImpact();
      unawaited(_tone('chat-record-cancel.wav'));
      discard();
      return;
    }
    if (elapsed < const Duration(milliseconds: 800)) {
      showSnack(context, 'Hold on a little longer to record a voice message.');
      discard();
      return;
    }
    File file;
    if (parts.length == 1) {
      file = File(parts.first);
    } else {
      try {
        file = await VideoEdit.concatAudio(parts);
        discard();
      } catch (e) {
        if (mounted)
          showSnack(
            context,
            'The voice message could not be prepared. Try again.',
            error: true,
          );
        discard();
        return;
      }
    }
    HapticFeedback.lightImpact();
    unawaited(_tone('chat-sent.wav'));
    unawaited(
      ref
          .read(uploadQueueProvider.notifier)
          .enqueue(
            chatId: widget.chatId,
            file: file,
            type: MessageType.voice,
            durationMs: elapsed.inMilliseconds,
            waveform: _downsample(_levels, 40),
            replyTo: ref.read(composerProvider(widget.chatId)).replyTo,
            viewOnce: viewOnce,
          ),
    );
    ref.read(composerProvider(widget.chatId).notifier).clear();
    widget.onSent();
  }

  void _onMicDown(PointerDownEvent e) {
    if (_recording) return;
    _holding = true;
    _lockRequested = false;
    _moved = false;
    _pressAt = DateTime.now();
    _pressOrigin = e.position;
    _lift.value = 0;
    unawaited(_startRecording());
  }

  /// Finger moved on the mic: up locks (hands-free), left cancels.
  void _onMicMove(PointerMoveEvent e) {
    if (!_holding || _pressOrigin == null) return;
    final o = e.position - _pressOrigin!;
    if (o.distance > 8) _moved = true;
    _lift.value = (-o.dy / 70).clamp(0.0, 1.0);
    if (!_recording) {
      if (o.dy < -70) _lockRequested = true;
      return;
    }
    if (_locked) return;
    _slide.value = o.dx.clamp(-200.0, 0.0);
    if (o.dx < -120) {
      _holding = false;
      _stopRecording(send: false);
    } else if (o.dy < -70) {
      HapticFeedback.selectionClick();
      setState(() => _locked = true);
      _slide.value = 0;
      _lift.value = 0;
    }
  }

  void _onMicUp({bool cancelled = false}) {
    if (!_holding) return;
    _holding = false;
    _lift.value = 0;
    // Not started yet: _startRecording sees the finger is gone (hands-free).
    if (!_recording || _locked) return;
    if (cancelled) {
      _stopRecording(send: false);
      return;
    }
    // A quick tap: keep recording hands-free (tap the send button to send).
    final quick =
        DateTime.now().difference(_pressAt ?? DateTime.now()) <
        const Duration(milliseconds: 350);
    if (quick && !_moved) {
      setState(() => _locked = true);
      return;
    }
    _stopRecording(send: true);
  }

  /// Peak per bucket: the stored waveform keeps the loud syllables.
  static List<double> _downsample(List<double> values, int n) {
    double r(double v) => (v * 100).roundToDouble() / 100;
    if (values.length <= n) return values.map(r).toList();
    final step = values.length / n;
    return [
      for (var i = 0; i < n; i++)
        r(
          values
              .sublist(
                (i * step).floor(),
                math.min(values.length, ((i + 1) * step).ceil()),
              )
              .reduce(math.max),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = ref.watch(composerProvider(widget.chatId));
    final brand = ref.watch(brandProvider);
    final hasText = _text.text.trim().isNotEmpty;
    final isGroup = ref.watch(
      chatInfoProvider(widget.chatId).select((c) => c.value?.isGroup ?? false),
    );
    ref.watch(chatSendModeProvider(widget.chatId));
    final hidden = _hiddenAudience(target);
    final hiddenMode = hidden != null;
    final replyHidden = target.replyTo?.isHidden ?? false;
    ref.listen(composerProvider(widget.chatId), (prev, next) {
      if (next.editing != null && prev?.editing?.id != next.editing!.id) {
        _text.text = next.editing!.text ?? '';
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
        _focus.requestFocus();
      } else if (next.replyTo != null) {
        _focus.requestFocus();
      }
    });

    return Material(
      color: theme.brightness == Brightness.dark
          ? const Color(0xFF0D1117)
          : const Color(0xFFF0F2F5),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (target.replyTo != null || target.editing != null)
              _TargetBanner(
                target: target,
                onClose: () {
                  if (target.editing != null) _text.clear();
                  ref.read(composerProvider(widget.chatId).notifier).clear();
                },
              ),
            // Lots of commas: offer it as a task list (checked before sending).
            if (!_recording &&
                target.editing == null &&
                widget.statusReply == null &&
                looksLikeTaskList(_text.text))
              _TaskHint(
                count: parseTaskText(_text.text).items.length,
                colour: brand.primary,
                onTap: () async {
                  final sent = await openTaskListEditor(
                    context,
                    ref,
                    widget.chatId,
                    text: _text.text,
                  );
                  if (!sent || !mounted) return;
                  _text.clear();
                  _draftTimer?.cancel();
                  if (_drafts)
                    ref.read(draftsProvider.notifier).clear(widget.chatId);
                  _setTyping(false);
                  widget.onSent();
                },
              ),
            // Groups: "@" lists the members to mention.
            if (isGroup &&
                !_recording &&
                widget.statusReply == null &&
                _mentionQuery() != null)
              _MentionPicker(
                chatId: widget.chatId,
                query: _mentionQuery()!,
                only: hidden,
                onPick: _insertMention,
              ),
            // Groups: who sees this message (above the keyboard while typing).
            if (isGroup &&
                !_recording &&
                widget.statusReply == null &&
                target.editing == null &&
                (hasText || hiddenMode || _anonymous))
              _AudienceTile(
                count: hidden
                    ?.where((u) => u != ref.read(currentUidProvider))
                    .length,
                replyingToHidden: replyHidden,
                anonymous: _anonymous && !hiddenMode,
                onTap: replyHidden ? null : _pickAudience,
                onClear: hiddenMode && !replyHidden
                    ? () => ref
                          .read(chatSendModeProvider(widget.chatId).notifier)
                          .reset()
                    : null,
                // Anonymous posts go to everyone (not with a hidden audience).
                onAnonymous: hiddenMode
                    ? null
                    : () => ref
                          .read(chatSendModeProvider(widget.chatId).notifier)
                          .setAnonymous(!_anonymous),
              ),
            if (_recording && _locked)
              _LockedRecorder(
                recorded: () => _recordedTotal,
                levels: _live,
                allLevels: _levels,
                paused: _paused,
                preview: _preview,
                viewOnce: _viewOnce,
                accent: brand.accent,
                send: brand.primary,
                onDelete: () => _stopRecording(send: false),
                onPause: _pauseRecording,
                onResume: _resumeRecording,
                onPlay: _togglePreview,
                onViewOnce: () => setState(() => _viewOnce = !_viewOnce),
                onSend: () => _stopRecording(send: true),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (_recording)
                      Expanded(
                        child: _RecordingPanel(
                          startedAt: _recordStart ?? DateTime.now(),
                          levels: _live,
                          slide: _slide,
                          locked: _locked,
                          accent: brand.accent,
                          onCancel: () => _stopRecording(send: false),
                        ),
                      )
                    else ...[
                      if (target.editing == null)
                        IconButton(
                          key: _plusKey,
                          tooltip: _attachOpen ? 'Keyboard' : 'Attach',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            _attachOpen ? Ionicons.keypadOutline : Ionicons.add,
                            size: 25,
                          ),
                          onPressed: _attach,
                        ),
                      // ── WhatsApp-style text field ──────────────────
                      Expanded(
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          decoration: BoxDecoration(
                            color: theme.brightness == Brightness.dark
                                ? const Color(0xFF1F2633)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: _text,
                                  focusNode: _focus,
                                  minLines: 1,
                                  maxLines: 6,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  keyboardType: TextInputType.multiline,
                                  onTap: () => setState(() {
                                    _emoji = false;
                                    _stickers = false;
                                    _attachOpen = false;
                                  }),
                                  style: const TextStyle(fontSize: 16),
                                  decoration: InputDecoration(
                                    hintText: target.editing != null
                                        ? 'Edit message'
                                        : 'Message',
                                    filled: false,
                                    isDense: true,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                  ),
                                ),
                              ),
                              // Sticker / keyboard toggle — always visible inside the field
                              if (target.editing == null &&
                                  !hiddenMode &&
                                  !_anonymous &&
                                  widget.statusReply == null)
                                GestureDetector(
                                  onTap: _toggleStickers,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      0,
                                      0,
                                      4,
                                      6,
                                    ),
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      child: Icon(
                                        _stickers
                                            ? Icons.keyboard_rounded
                                            : Icons.emoji_emotions_outlined,
                                        key: ValueKey(_stickers),
                                        size: 24,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 4),
                            ],
                          ),
                        ),
                      ),
                      // Camera — only on phones, not desktop
                      if (!hasText &&
                          target.editing == null &&
                          !PlatformInfo.isDesktop)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: IconButton(
                            tooltip: 'Camera',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Ionicons.cameraOutline, size: 24),
                            onPressed: _openCamera,
                          ),
                        ),
                    ],
                    Padding(
                      key: const ValueKey('composer-action'),
                      padding: const EdgeInsets.only(left: 2, right: 2),
                      child: _recording && _locked
                          ? _RoundButton(
                              icon: Ionicons.send,
                              tooltip: 'Send voice message',
                              onTap: () => _stopRecording(send: true),
                              colour: brand.primary,
                              size: 40,
                            )
                          : hasText || target.editing != null
                          ? _RoundButton(
                              icon: target.editing != null
                                  ? Ionicons.checkmark
                                  : Ionicons.send,
                              tooltip: hiddenMode
                                  ? 'Send to the chosen people'
                                  : 'Send',
                              onTap: hasText || target.editing != null
                                  ? _send
                                  : null,
                              colour: hiddenMode
                                  ? const Color(0xFF7C3AED)
                                  : (_anonymous && isGroup
                                        ? const Color(0xFF374151)
                                        : brand.primary),
                            )
                          : Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.bottomCenter,
                              children: [
                                // Lock hint above the mic while holding (WhatsApp).
                                if (_recording && !_locked)
                                  Positioned(
                                    bottom: 54,
                                    child: ValueListenableBuilder<double>(
                                      valueListenable: _lift,
                                      builder: (_, lift, _) => _LockHint(
                                        lift: lift,
                                        accent: brand.primary,
                                      ),
                                    ),
                                  ),
                                Listener(
                                  // Recording starts on touch: hold and lift to
                                  // send, swipe up to lock, left to cancel, tap
                                  // for hands-free.
                                  onPointerDown: _onMicDown,
                                  onPointerMove: _onMicMove,
                                  onPointerUp: (_) => _onMicUp(),
                                  onPointerCancel: (_) =>
                                      _onMicUp(cancelled: true),
                                  child: AnimatedScale(
                                    scale: _recording ? 1.25 : 1,
                                    duration: const Duration(milliseconds: 160),
                                    child: _RoundButton(
                                      icon: Ionicons.mic,
                                      tooltip: 'Hold to record a voice message',
                                      showTooltip: false,
                                      onTap: null,
                                      colour: _recording
                                          ? AppColors.danger
                                          : (theme.brightness == Brightness.dark
                                                ? Colors.white
                                                : brand.primary),
                                      iconColour:
                                          _recording ||
                                              theme.brightness !=
                                                  Brightness.dark
                                          ? Colors.white
                                          : Colors.black,
                                      size: 38,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            if (_emoji)
              SizedBox(
                height: 280,
                child: EmojiPicker(textEditingController: _text),
              ),
            if (_stickers && !_recording)
              _StickerKeyboard(
                chatId: widget.chatId,
                onPick: _sendSticker,
                onGif: _pickGif,
              ),
            if (_attachOpen && !_recording)
              _AttachGrid(
                tiles: _attachTiles(),
                onPick: (v) => _attach(direct: v),
              ),
          ],
        ),
      ),
    );
  }
}

/// The padlock above the mic while holding: rises and fills as the finger
/// moves up; at the top the recording locks.
class _LockHint extends StatelessWidget {
  const _LockHint({required this.lift, required this.accent});
  final double lift;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      offset: Offset(0, -lift * 18),
      child: Container(
        width: 38,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF1F2633)
              : Colors.white,
          borderRadius: BorderRadius.circular(19),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              lift >= 1 ? Ionicons.lockClosed : Ionicons.lockOpenOutline,
              size: 18,
              color: lift > 0.5 ? accent : scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Icon(
              Ionicons.chevronUp,
              size: 14,
              color: scheme.onSurfaceVariant.withValues(
                alpha: 0.4 + 0.6 * lift,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hands-free recording (WhatsApp): time and live bars (or, paused, a
/// player for what was recorded) with the view-once "1" on the right; below,
/// delete, pause / record on, and send.
class _LockedRecorder extends StatefulWidget {
  const _LockedRecorder({
    required this.recorded,
    required this.levels,
    required this.allLevels,
    required this.paused,
    required this.preview,
    required this.viewOnce,
    required this.accent,
    required this.send,
    required this.onDelete,
    required this.onPause,
    required this.onResume,
    required this.onPlay,
    required this.onViewOnce,
    required this.onSend,
  });
  final Duration Function() recorded;
  final ValueListenable<List<double>> levels;
  final List<double> allLevels;
  final bool paused;
  final AudioPlayer preview;
  final bool viewOnce;
  final Color accent;
  final Color send;
  final VoidCallback onDelete, onPause, onResume, onPlay, onViewOnce, onSend;

  @override
  State<_LockedRecorder> createState() => _LockedRecorderState();
}

class _LockedRecorderState extends State<_LockedRecorder> {
  // Ten times a second, so the seconds change right on time.
  late final Timer _clock = Timer.periodic(const Duration(milliseconds: 100), (
    _,
  ) {
    if (mounted && !widget.paused) setState(() {});
  });

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  /// The whole recording as ~48 bars (peak per bucket) for the paused player.
  List<double> _bars() {
    final v = widget.allLevels;
    const n = 48;
    if (v.isEmpty) return const [];
    if (v.length <= n) return v;
    final step = v.length / n;
    return [
      for (var i = 0; i < n; i++)
        v
            .sublist(
              (i * step).floor(),
              math.min(v.length, ((i + 1) * step).ceil()),
            )
            .reduce(math.max),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final total = widget.recorded();
    final viewOnceBtn = Tooltip(
      message: widget.viewOnce ? 'View once on' : 'View once',
      child: InkResponse(
        onTap: widget.onViewOnce,
        radius: 22,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.viewOnce ? widget.accent : Colors.transparent,
            border: Border.all(
              color: widget.viewOnce ? widget.accent : scheme.onSurface,
              width: 1.6,
            ),
          ),
          child: Text(
            '1',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: widget.viewOnce ? Colors.white : scheme.onSurface,
            ),
          ),
        ),
      ),
    );

    final Widget top = widget.paused
        // Paused: play back what was recorded.
        ? Container(
            height: 48,
            padding: const EdgeInsets.only(left: 4, right: 14),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF1F2633) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Theme.of(context).dividerColor.withValues(alpha: 0.6),
                width: 0.6,
              ),
            ),
            child: StreamBuilder<Duration>(
              stream: widget.preview.positionStream,
              builder: (context, snap) {
                final playing =
                    widget.preview.playing &&
                    widget.preview.processingState != ProcessingState.completed;
                // Position over the whole recording (several parts).
                var at = snap.data ?? Duration.zero;
                final index = widget.preview.currentIndex ?? 0;
                final seq = widget.preview.sequence;
                for (var i = 0; i < index && i < seq.length; i++) {
                  at += seq[i].duration ?? Duration.zero;
                }
                final progress = total.inMilliseconds == 0
                    ? 0.0
                    : at.inMilliseconds / total.inMilliseconds;
                return Row(
                  children: [
                    IconButton(
                      tooltip: playing ? 'Pause' : 'Play',
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 30,
                      ),
                      onPressed: widget.onPlay,
                    ),
                    Expanded(
                      child: CustomPaint(
                        painter: WaveformPainter(
                          _bars(),
                          playing || at > Duration.zero ? progress : 0,
                          widget.accent,
                          rest: scheme.onSurface.withValues(alpha: 0.3),
                          thumb: widget.accent,
                        ),
                        size: const Size(double.infinity, 28),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      durationLabel(playing || at > Duration.zero ? at : total),
                      style: const TextStyle(
                        fontSize: 15,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );
              },
            ),
          )
        // Recording: running time and live bars.
        : SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 12),
                SizedBox(
                  width: 56,
                  child: Text(
                    durationLabel(total),
                    style: const TextStyle(
                      fontSize: 18,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _LiveBars(
                        widget.levels,
                        scheme.onSurface.withValues(alpha: 0.8),
                      ),
                      size: const Size(double.infinity, 34),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: top),
              const SizedBox(width: 10),
              viewOnceBtn,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Delete recording',
                icon: const Icon(Ionicons.trashOutline, size: 26),
                onPressed: widget.onDelete,
              ),
              const Spacer(),
              // Pause (red outline) while recording; the red mic records on.
              IconButton(
                tooltip: widget.paused
                    ? 'Continue recording'
                    : 'Pause recording',
                iconSize: 34,
                icon: Icon(
                  widget.paused
                      ? Ionicons.mic
                      : Icons.pause_circle_outline_rounded,
                  color: AppColors.danger,
                ),
                onPressed: widget.paused ? widget.onResume : widget.onPause,
              ),
              const Spacer(),
              _RoundButton(
                icon: Ionicons.send,
                tooltip: 'Send voice message',
                onTap: widget.onSend,
                colour: widget.send,
                size: 48,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// While recording: pulsing red dot, running time, and either "slide to
/// cancel" (holding) or a delete button (locked), with live bars that
/// repaint on their own (no composer rebuilds).
class _RecordingPanel extends StatefulWidget {
  const _RecordingPanel({
    required this.startedAt,
    required this.levels,
    required this.slide,
    required this.locked,
    required this.accent,
    required this.onCancel,
  });
  final DateTime startedAt;
  final ValueListenable<List<double>> levels;
  final ValueListenable<double> slide;
  final bool locked;
  final Color accent;
  final VoidCallback onCancel;

  @override
  State<_RecordingPanel> createState() => _RecordingPanelState();
}

class _RecordingPanelState extends State<_RecordingPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  late final Timer _clock = Timer.periodic(
    const Duration(milliseconds: 100),
    (_) => setState(() {}),
  );

  @override
  void dispose() {
    _clock.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final elapsed = DateTime.now().difference(widget.startedAt);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (widget.locked)
            IconButton(
              tooltip: 'Delete recording',
              icon: const Icon(Ionicons.trashOutline, color: AppColors.danger),
              onPressed: widget.onCancel,
            )
          else
            const SizedBox(width: 12),
          FadeTransition(
            opacity: Tween(begin: 0.25, end: 1.0).animate(_pulse),
            child: const Icon(
              Ionicons.ellipse,
              color: AppColors.danger,
              size: 12,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: Text(
              durationLabel(elapsed),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: widget.locked
                ? RepaintBoundary(
                    child: CustomPaint(
                      painter: _LiveBars(widget.levels, widget.accent),
                      size: const Size(double.infinity, 36),
                    ),
                  )
                : ValueListenableBuilder<double>(
                    valueListenable: widget.slide,
                    builder: (_, dx, _) => Transform.translate(
                      offset: Offset(dx * 0.6, 0),
                      child: Opacity(
                        opacity: (1 + dx / 140).clamp(0.2, 1.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _LiveBars(
                                    widget.levels,
                                    widget.accent,
                                  ),
                                  size: const Size(double.infinity, 36),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Ionicons.chevronBack,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            Text(
                              'Slide to cancel',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Ionicons.lockClosedOutline,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

/// Live level bars, newest on the right, centred; repaints from [levels].
class _LiveBars extends CustomPainter {
  _LiveBars(this.levels, this.colour) : super(repaint: levels);
  final ValueListenable<List<double>> levels;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0;
    final values = levels.value;
    final count = (size.width / step).floor();
    final shown = values.length > count
        ? values.sublist(values.length - count)
        : values;
    final paint = Paint()
      ..color = colour
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final mid = size.height / 2;
    for (var i = 0; i < shown.length; i++) {
      final x = size.width - (shown.length - i) * step + step / 2;
      final h = math.max(3.0, shown[i] * size.height);
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_LiveBars old) => old.colour != colour;
}

/// The inline "+" grid: four across, round tiles with coloured icons.
class _AttachGrid extends StatelessWidget {
  const _AttachGrid({required this.tiles, required this.onPick});
  final List<SheetTile<String>> tiles;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(6, 2, 6, 0),
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: LayoutBuilder(
        builder: (_, box) {
          // Four across on phones, more on wide windows.
          final cols = (box.maxWidth / 96).floor().clamp(4, 8);
          final w = box.maxWidth / cols;
          return Wrap(
            runSpacing: 18,
            children: [
              for (final t in tiles)
                SizedBox(
                  width: w,
                  child: Semantics(
                    button: true,
                    label: t.label,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onPick(t.value);
                      },
                      child: Column(
                        children: [
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              color: dark
                                  ? const Color(0xFF2C2C2E)
                                  : const Color(0xFFF2F2F7),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              t.icon,
                              color: dark || t.colour != const Color(0xFFE5E5EA)
                                  ? t.colour
                                  : Colors.black54,
                              size: 30,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            t.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.colour,
    required this.tooltip,
    this.iconColour = Colors.white,
    this.size = 40,
    this.showTooltip = true,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final Color colour;
  final String tooltip;
  final Color iconColour;
  final double size;

  /// Off for the mic: a tooltip opens on long press, i.e. while recording.
  final bool showTooltip;
  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: colour,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: iconColour, size: size * 0.5),
        ),
      ),
    );
    return showTooltip
        ? Tooltip(message: tooltip, child: button)
        : Semantics(button: true, label: tooltip, child: button);
  }
}

class _TargetBanner extends ConsumerWidget {
  const _TargetBanner({required this.target, required this.onClose});
  final ComposerTarget target;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final m = target.editing ?? target.replyTo!;
    final me = ref.watch(currentUidProvider);
    final who = target.editing != null
        ? 'Editing message'
        : (m.senderId == me
              ? 'Replying to yourself'
              : 'Replying to ${ref.watch(displayNameProvider(m.senderId))}');
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.sm, Gap.sm, Gap.sm, 0),
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, 0, Gap.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border(
          left: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  who,
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  m.text ?? m.type.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Ionicons.close),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// "Send as a task list" above the text field when the text has many commas.
class _TaskHint extends StatelessWidget {
  const _TaskHint({
    required this.count,
    required this.colour,
    required this.onTap,
  });
  final int count;
  final Color colour;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
    child: Material(
      color: colour.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(Icons.checklist_rounded, color: colour, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Send as a task list',
                        style: TextStyle(
                          color: colour,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      TextSpan(text: '  ·  $count tasks, tickable'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colour),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Desktop attach menu: round icons in a floating card above "+".
class _AttachPopover extends StatelessWidget {
  const _AttachPopover({required this.tiles, required this.onPick});
  final List<SheetTile<String>> tiles;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF2B2B2B) : Colors.white,
      elevation: 18,
      shadowColor: Colors.black54,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: dark ? const Color(0xFF3D3D3D) : const Color(0xFFE5E2DE),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
        child: SizedBox(
          width: 4 * 76,
          child: Wrap(
            children: [
              for (final t in tiles)
                _AttachPopoverTile(tile: t, onTap: () => onPick(t.value)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachPopoverTile extends StatefulWidget {
  const _AttachPopoverTile({required this.tile, required this.onTap});
  final SheetTile<String> tile;
  final VoidCallback onTap;

  @override
  State<_AttachPopoverTile> createState() => _AttachPopoverTileState();
}

class _AttachPopoverTileState extends State<_AttachPopoverTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final circle = dark ? const Color(0xFF3A3A3A) : const Color(0xFFF0EEEB);
    final colour = widget.tile.colour;
    // Grey tiles (camera, contact) keep a visible icon on the grey circle.
    final iconColour = colour.computeLuminance() > 0.7
        ? Theme.of(context).colorScheme.onSurface
        : colour;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 76,
          height: 84,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _hover ? Color.lerp(circle, colour, 0.18) : circle,
                  shape: BoxShape.circle,
                ),
                child: Icon(widget.tile.icon, size: 20, color: iconColour),
              ),
              const SizedBox(height: 6),
              Text(
                widget.tile.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Web and desktop "Contact": the phone's synced ChitChat contacts.
class _PhoneContactPicker extends ConsumerStatefulWidget {
  const _PhoneContactPicker();

  @override
  ConsumerState<_PhoneContactPicker> createState() =>
      _PhoneContactPickerState();
}

class _PhoneContactPickerState extends ConsumerState<_PhoneContactPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(phoneContactsProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Share contact',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              hintText: 'Search name or number',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        ),
        Flexible(
          child: all.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator.adaptive(),
            ),
            error: (_, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load your contacts.',
                style: TextStyle(color: muted),
              ),
            ),
            data: (list) {
              final digits = _q.replaceAll(RegExp(r'[^0-9+]'), '');
              final hits = list
                  .where(
                    (c) =>
                        _q.isEmpty ||
                        c.name.toLowerCase().contains(_q) ||
                        (digits.length >= 3 && c.phone.contains(digits)),
                  )
                  .toList();
              if (hits.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    list.isEmpty
                        ? 'Your contacts come from your phone. Open ChitChat on your phone once to load them here.'
                        : 'No contacts match "$_q"',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                );
              }
              return ListView.builder(
                shrinkWrap: true,
                itemCount: hits.length,
                itemBuilder: (_, i) {
                  final c = hits[i];
                  return ListTile(
                    leading: Avatar(
                      name: c.name,
                      photoPath: c.photoPath,
                      size: 38,
                    ),
                    title: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(prettyPhone(c.phone)),
                    onTap: () => Navigator.pop(context, c),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Above the keyboard in a group: "Everyone in the group" or "Only N people
/// Above the keyboard in a group: what the next message does, and two
/// clearly different switches: "Choose people" (hidden from the others) and
/// "Anonymous" (no name or photo). A reply to a hidden message says so.
class _AudienceTile extends StatelessWidget {
  const _AudienceTile({
    required this.count,
    required this.replyingToHidden,
    this.anonymous = false,
    this.onTap,
    this.onClear,
    this.onAnonymous,
  });
  final int? count;
  final bool replyingToHidden;
  final bool anonymous;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final VoidCallback? onAnonymous;

  static const violet = Color(0xFF7C3AED);
  static const ink = Color(0xFF111827);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final hidden = count != null;
    final (Color tint, IconData icon, String text) = replyingToHidden
        ? (
            violet,
            Ionicons.eyeOffOutline,
            'Replying to a hidden message: only the people it was sent to see it',
          )
        : hidden
        ? (
            violet,
            Ionicons.eyeOffOutline,
            'Only ${count == 1 ? '1 person' : '$count people'} will see this',
          )
        : anonymous
        ? (
            dark ? Colors.white : ink,
            Icons.theater_comedy_rounded,
            'Anonymous: nobody sees your name, photo or number',
          )
        : (
            theme.colorScheme.onSurfaceVariant,
            Ionicons.peopleOutline,
            'Everyone in the group will see this',
          );
    final bg = hidden || replyingToHidden
        ? violet.withValues(alpha: dark ? 0.2 : 0.08)
        : anonymous
        ? (dark ? Colors.white10 : const Color(0xFFE5E7EB))
        : Colors.transparent;

    Widget pill({
      required IconData icon,
      required String label,
      required bool on,
      required Color colour,
      VoidCallback? tap,
    }) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Material(
        color: on ? colour : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: on ? colour : theme.dividerColor, width: 1),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: on ? Colors.white : colour),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: on ? Colors.white : colour,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Container(
      color: bg,
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          Icon(icon, size: 17, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: hidden || anonymous
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: tint,
              ),
            ),
          ),
          if (!replyingToHidden) ...[
            if (onClear != null)
              pill(
                icon: Ionicons.closeCircle,
                label: 'Everyone',
                on: false,
                colour: violet,
                tap: onClear,
              )
            else if (onTap != null && !anonymous)
              pill(
                icon: Ionicons.eyeOffOutline,
                label: 'Choose people',
                on: false,
                colour: violet,
                tap: onTap,
              ),
            if (onAnonymous != null)
              pill(
                icon: Icons.theater_comedy_rounded,
                label: anonymous ? 'Anonymous on' : 'Anonymous',
                on: anonymous,
                colour: dark && !anonymous ? Colors.white70 : ink,
                tap: onAnonymous,
              ),
          ],
        ],
      ),
    );
  }
}

/// Who should see the next message: the group's members with ticks.
class _AudienceSheet extends ConsumerStatefulWidget {
  const _AudienceSheet({required this.members, required this.selected});
  final List<String> members;
  final List<String>? selected;
  @override
  ConsumerState<_AudienceSheet> createState() => _AudienceSheetState();
}

class _AudienceSheetState extends ConsumerState<_AudienceSheet> {
  late final Set<String> _on = {...(widget.selected ?? widget.members)};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    const violet = Color(0xFF7C3AED);
    final all = _on.length == widget.members.length;
    final mq = MediaQuery.of(context);
    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.8),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: violet.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Ionicons.eyeOffOutline,
                      color: violet,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Who should see this?',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                "People you leave out won't get this message or any replies to it, and won't know it exists.",
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
            CheckboxListTile(
              value: all,
              onChanged: (v) => setState(() {
                _on
                  ..clear()
                  ..addAll(v == true ? widget.members : const <String>[]);
              }),
              title: const Text(
                'Everyone',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              controlAffinity: ListTileControlAffinity.trailing,
              activeColor: violet,
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final uid in widget.members)
                    CheckboxListTile(
                      value: _on.contains(uid),
                      onChanged: (v) => setState(
                        () => v == true ? _on.add(uid) : _on.remove(uid),
                      ),
                      secondary: Avatar(
                        name: ref.watch(displayNameProvider(uid)),
                        photoPath: ref
                            .watch(userProfileProvider(uid))
                            .value
                            ?.photoPath,
                        size: 38,
                      ),
                      title: Text(
                        ref.watch(displayNameProvider(uid)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      controlAffinity: ListTileControlAffinity.trailing,
                      activeColor: violet,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: FilledButton(
                onPressed: _on.isEmpty
                    ? null
                    : () => Navigator.pop(context, _on.toList()),
                style: FilledButton.styleFrom(
                  backgroundColor: all ? null : violet,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  all
                      ? 'Everyone'
                      : 'Only ${_on.length == 1 ? '1 person' : '${_on.length} people'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Members of the group matching what is typed after "@": the names saved
/// in my contacts first, the others by number. A hidden message only lists
/// the people who get it.
class _MentionPicker extends ConsumerWidget {
  const _MentionPicker({
    required this.chatId,
    required this.query,
    required this.onPick,
    this.only,
  });
  final String chatId;
  final String query;
  final List<String>? only;
  final void Function(String uid, String name) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final members =
        ref.watch(chatInfoProvider(chatId)).value?.members ?? const <String>[];
    final q = query.toLowerCase();
    final rows =
        <({String uid, String name, bool saved})>[
              for (final uid in members)
                if (uid != me && (only == null || only!.contains(uid)))
                  (
                    uid: uid,
                    name: ref.watch(displayNameProvider(uid)),
                    saved: (ref.watch(savedNameProvider(uid)) ?? '').isNotEmpty,
                  ),
            ]
            .where(
              (r) =>
                  r.name.isNotEmpty &&
                  (q.isEmpty || r.name.toLowerCase().contains(q)),
            )
            .toList()
          ..sort(
            (a, b) => a.saved == b.saved
                ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
                : (a.saved ? -1 : 1),
          );
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxHeight: 220),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF161D2A)
            : Colors.white,
        border: Border(
          top: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.5),
            width: 0.6,
          ),
        ),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          for (final r in rows)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: Avatar(
                name: r.name,
                photoPath: ref
                    .watch(userProfileProvider(r.uid))
                    .value
                    ?.photoPath,
                size: 34,
              ),
              title: Text(
                r.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: r.saved
                  ? null
                  : const Text(
                      'Not in your contacts',
                      style: TextStyle(fontSize: 12),
                    ),
              onTap: () => onPick(r.uid, r.name),
            ),
        ],
      ),
    );
  }
}

// ── WhatsApp-style sticker + GIF keyboard ─────────────────────────────────────
/// Replaces the system keyboard when the sticker icon is tapped.
/// Layout: search bar → GIF/sticker toggle pills → grid.
/// No tabs. Stickers cached on first load.
class _StickerKeyboard extends ConsumerStatefulWidget {
  const _StickerKeyboard({
    required this.chatId,
    required this.onPick,
    required this.onGif,
  });
  final String chatId;
  final ValueChanged<Sticker> onPick;
  final VoidCallback onGif;

  @override
  ConsumerState<_StickerKeyboard> createState() => _StickerKeyboardState();
}

class _StickerKeyboardState extends ConsumerState<_StickerKeyboard> {
  bool _showGif = false;
  String _search = '';
  final _searchCtrl = TextEditingController();
  bool _warmed = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_warmed) {
      _warmed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final stickers = ref.read(myStickersProvider).value ?? [];
        ref.read(stickerCacheProvider).warmBatch(stickers, context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF111318) : const Color(0xFFF2F3F5);
    final pillBg = dark ? const Color(0xFF2A2D35) : const Color(0xFFE2E4E9);
    final activeBg = dark ? const Color(0xFF3D4150) : Colors.white;

    return Container(
      height: 320,
      color: bg,
      child: Column(
        children: [
          // ── drag handle ──
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // ── search + toggle row ──
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                // Search box
                Expanded(
                  child: Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xFF1F2228) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) =>
                          setState(() => _search = v.toLowerCase()),
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: _showGif ? 'Search GIFs' : 'Search stickers',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        filled: false,
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 9),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // GIF / Sticker pills
                Container(
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.all(2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Pill(
                        label: 'GIF',
                        active: _showGif,
                        activeBg: activeBg,
                        onTap: () {
                          setState(() {
                            _showGif = true;
                            _search = '';
                            _searchCtrl.clear();
                          });
                          // Delegate to the GIF picker immediately
                          widget.onGif();
                        },
                      ),
                      _Pill(
                        label: '😊',
                        active: !_showGif,
                        activeBg: activeBg,
                        onTap: () {
                          setState(() {
                            _showGif = false;
                            _search = '';
                            _searchCtrl.clear();
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Manage button
                GestureDetector(
                  onTap: () => createStickerFlow(context),
                  child: Text(
                    'Manage',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ── sticker grid ──
          Expanded(
            child: _StickerGrid(search: _search, onPick: widget.onPick),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.active,
    required this.activeBg,
    required this.onTap,
  });
  final String label;
  final bool active;
  final Color activeBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: active ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        boxShadow: active
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
  );
}

class _StickerGrid extends ConsumerWidget {
  const _StickerGrid({required this.search, required this.onPick});
  final String search;
  final ValueChanged<Sticker> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allAsync = ref.watch(myStickersProvider);
    final recentIds = ref.watch(recentStickersProvider);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final all = allAsync.value ?? const <Sticker>[];
    final filtered = search.isEmpty
        ? all
        : all.where((s) => s.id.toLowerCase().contains(search)).toList();
    final byId = {for (final s in all) s.id: s};
    final recent = search.isEmpty
        ? [
            for (final id in recentIds)
              if (byId[id] != null) byId[id]!,
          ]
        : const <Sticker>[];

    return CustomScrollView(
      slivers: [
        // ── Create sticker tile (always first) ─────────────────────────────
        if (search.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  // Create tile
                  _CreateTile(scheme: scheme),
                  const SizedBox(width: 6),
                  // Recent row
                  Expanded(
                    child: SizedBox(
                      height: 80,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: recent.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, i) => GestureDetector(
                          onTap: () {
                            ref
                                .read(recentStickersProvider.notifier)
                                .used(recent[i].id);
                            onPick(recent[i]);
                          },
                          child: StickerView(
                            sticker: recent[i],
                            size: 72,
                            animate: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        // ── Main grid ──────────────────────────────────────────────────────
        allAsync.isLoading && all.isEmpty
            ? const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : filtered.isEmpty && search.isNotEmpty
            ? SliverFillRemaining(
                child: Center(
                  child: Text(
                    'No stickers matching "$search"',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            : SliverPadding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate((_, i) {
                    final s = filtered[i];
                    return GestureDetector(
                      onTap: () {
                        ref.read(recentStickersProvider.notifier).used(s.id);
                        onPick(s);
                      },
                      onLongPress: () => showMyStickerSheet(
                        context,
                        ref,
                        s,
                        onSend: () {
                          ref.read(recentStickersProvider.notifier).used(s.id);
                          onPick(s);
                        },
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.04)
                              : Colors.black.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.all(4),
                        child: StickerView(
                          sticker: s,
                          size: 72,
                          animate: false,
                        ),
                      ),
                    );
                  }, childCount: filtered.length),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 1,
                  ),
                ),
              ),
      ],
    );
  }
}

class _CreateTile extends StatelessWidget {
  const _CreateTile({required this.scheme});
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => createStickerFlow(context),
    child: Container(
      width: 80,
      height: 80,
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_rounded, size: 26, color: scheme.primary),
          const SizedBox(height: 2),
          Text(
            'Create',
            style: TextStyle(
              fontSize: 11,
              color: scheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
