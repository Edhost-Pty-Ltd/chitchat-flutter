import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:uuid/uuid.dart';
import '../../../core/data_saver/data_saver.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_providers.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/utils/formatters.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../../profile/data/profile_repository.dart';
import '../../gifs/domain/gif.dart';
import '../../gifs/widgets/gif_picker.dart';
import '../../stickers/domain/sticker.dart';
import '../../stickers/widgets/sticker_panel.dart';
import '../../stickers/widgets/sticker_view.dart';
import '../data/status_drafts.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../domain/status_stickers.dart';
import '../widgets/close_friends_sheet.dart';
import '../widgets/schedule_sheet.dart';
import '../widgets/status_audio.dart';
import '../widgets/status_sticker_views.dart';
import '../providers/status_upload.dart';
import '../../profile/providers/display_name.dart';
import '../widgets/status_privacy_sheet.dart';
import '../../../core/widgets/app_sheet.dart';

/// Close exactly as the screen's X button does. This intentionally avoids
/// removing ModalRoutes by object: nested GoRouter navigators can report a
/// route as active but not current, making Send appear to do nothing.
/// [result]: what the opener gets back; `true` means it was sent (the
/// share flow then opens that chat).
bool closeEditor(BuildContext context, [Object? result]) {
  FocusManager.instance.primaryFocus?.unfocus();
  final nav = Navigator.of(context);
  if (nav.canPop()) {
    nav.pop(result);
    return true;
  }
  final root = Navigator.of(context, rootNavigator: true);
  if (root != nav && root.canPop()) {
    root.pop(result);
    return true;
  }
  return false;
}

/// Text status (RN CreateStatusModal, sheet 'text'), with live stickers
/// (poll, question, link, place), background audio, Close friends, "Post
/// later" and drafts.
class StatusComposerScreen extends ConsumerStatefulWidget {
  const StatusComposerScreen({super.key, this.initialText, this.initialBackground, this.resharedFrom, this.draft, this.draftFiles = const []});

  /// Reshare of a text status: its text and colour to start from.
  final String? initialText;
  final int? initialBackground;
  final String? resharedFrom;

  /// Carry on with a saved draft ([draftFiles]: working copies of its files).
  final StatusDraft? draft;
  final List<File> draftFiles;

  @override
  ConsumerState<StatusComposerScreen> createState() => _StatusComposerScreenState();
}

class _StatusComposerScreenState extends ConsumerState<StatusComposerScreen> {
  late final _text = TextEditingController(text: widget.initialText ?? (widget.draft?.data['text'] as String?));
  late int _colour = () {
    final saved = (widget.draft?.data['colour'] as num?)?.toInt();
    if (saved != null && saved >= 0 && saved < kStatusColours.length) return saved;
    final i = kStatusColours.indexWhere((c) => c.bg == widget.initialBackground);
    return i < 0 ? 0 : i;
  }();
  bool _posting = false;
  bool _leaving = false;
  late bool _closeFriends = widget.draft?.data['closeFriends'] == true;
  DateTime? _publishAt;
  String? get _draftId => widget.draft?.id;
  late List<StatusSticker> _stickers = [
    for (final m in (widget.draft?.data['stickers'] as List? ?? const [])) ?StatusSticker.tryParse(m),
  ];
  StatusAudioChoice? _audio;
  final _area = GlobalKey();

  @override
  void initState() {
    super.initState();
    final a = widget.draft?.data['audio'];
    if (a is Map && a['file'] is int && (a['file'] as int) < widget.draftFiles.length) {
      _audio = StatusAudioChoice(
        file: widget.draftFiles[a['file'] as int],
        name: a['name'] as String? ?? 'Audio',
        startMs: (a['startMs'] as num?)?.toInt() ?? 0,
        clipMs: (a['clipMs'] as num?)?.toInt() ?? 15000,
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _hasContent => _text.text.trim().isNotEmpty || _stickers.isNotEmpty || _audio != null;

  StatusExtras get _extras => StatusExtras(
        closeFriends: _closeFriends,
        stickers: _stickers,
        audio: _audio?.file,
        audioName: _audio?.name,
        audioStartMs: _audio?.startMs,
        audioMs: _audio?.clipMs,
        publishAt: _publishAt,
      );

  Future<void> _post() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    if (_posting) return;
    final at = _publishAt;
    final problem = at == null ? null : scheduleProblem(at);
    if (problem != null) {
      showSnack(context, problem);
      return;
    }
    setState(() => _posting = true);
    try {
      final c = kStatusColours[_colour];
      final uploads = ref.read(statusUploadsProvider.notifier);
      final extras = _extras;
      final draftId = _draftId;
      if (!closeEditor(context)) {
        throw StateError('The status editor could not close.');
      }
      // Queue only after the editor is visibly leaving.
      uploads.postText(text: text, backgroundColor: c.bg, textColor: c.fg, resharedFrom: widget.resharedFrom, extras: extras);
      if (draftId != null) {
        unawaited(ref.read(statusDraftStoreProvider).delete(draftId).then((_) => ref.invalidate(statusDraftsProvider)));
      }
      return;
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<bool> _saveDraft() async {
    try {
      final files = <File>[];
      final a = _audio;
      await ref.read(statusDraftStoreProvider).save(
        id: _draftId,
        kind: 'text',
        files: files..addAll(a == null ? const [] : [a.file]),
        data: {
          'text': _text.text,
          'colour': _colour,
          'closeFriends': _closeFriends,
          'stickers': [for (final s in _stickers) s.toMap()],
          if (a != null) 'audio': {'file': 0, 'name': a.name, 'startMs': a.startMs, 'clipMs': a.clipMs},
        },
      );
      ref.invalidate(statusDraftsProvider);
      return true;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    }
  }

  Future<void> _askLeave() async {
    final v = await showChoiceSheet<String>(
      context,
      title: 'Save draft?',
      message: 'Keep this status on your phone to finish later.',
      choices: const [
        Choice('save', 'Save draft', icon: Icons.bookmark_add_outlined),
        Choice('discard', 'Discard', icon: Icons.delete_outline_rounded, destructive: true),
      ],
    );
    if (v == null || !mounted) return;
    if (v == 'save' && !await _saveDraft()) return;
    if (!mounted) return;
    if (v == 'save') showSnack(context, 'Draft saved. Find it in My status.');
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _addSticker(StatusStickerKind kind) async {
    if (_stickers.any((s) => s.kind == kind)) {
      showSnack(context, 'A status can have one ${kind.name}.');
      return;
    }
    final s = kind == StatusStickerKind.location ? await pickLocationSticker(context) : await showCreateStickerSheet(context, kind);
    if (s == null || !mounted) return;
    final y = switch (kind) {
      StatusStickerKind.poll || StatusStickerKind.question => 0.55,
      StatusStickerKind.link => 0.8,
      StatusStickerKind.location => 0.72,
    };
    setState(() => _stickers = [..._stickers, s.placed(x: 0.15, y: y, w: s.w, rotation: 0)]);
  }

  Future<void> _closeFriendsTap() async {
    if (_closeFriends) {
      setState(() => _closeFriends = false);
      return;
    }
    var list = ref.read(closeFriendsProvider).value ?? const <String>[];
    if (list.isEmpty) {
      final picked = await editCloseFriends(context, ref);
      if (picked == null || picked.isEmpty) return;
      list = picked;
    }
    if (mounted) setState(() => _closeFriends = true);
  }

  Future<void> _schedule() async {
    final at = await showScheduleSheet(context, initial: _publishAt);
    if (at != null && mounted) setState(() => _publishAt = at);
  }

  Future<void> _pickAudio() async {
    try {
      final choice = await pickStatusAudio(context);
      if (choice != null && mounted) setState(() => _audio = choice);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Live stickers can be dragged around the status (x and y are kept as
  /// fractions of the area).
  Widget _stickerLayer(Color fg) => LayoutBuilder(builder: (context, box) {
        return Stack(clipBehavior: Clip.none, children: [
          for (final s in _stickers)
            Positioned(
              left: s.x * box.maxWidth,
              top: s.y * box.maxHeight,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() {
                  final i = _stickers.indexOf(s);
                  if (i < 0) return;
                  final next = s.placed(
                    x: (s.x + d.delta.dx / box.maxWidth).clamp(-0.1, 0.9),
                    y: (s.y + d.delta.dy / box.maxHeight).clamp(0.0, 0.92),
                    w: s.w,
                    rotation: s.rotation,
                  );
                  _stickers = [..._stickers]..[i] = next;
                }),
                onLongPress: () => setState(() => _stickers = [..._stickers]..remove(s)),
                // The same transform the viewer uses, so it lands in the same place.
                child: Transform.rotate(
                  angle: s.rotation,
                  child: Transform.scale(
                    scale: (s.w * box.maxWidth / kStickerBaseWidth).clamp(0.3, 4.0),
                    child: StatusStickerCard(sticker: s),
                  ),
                ),
              ),
            ),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    final c = kStatusColours[_colour];
    final fg = Color(c.fg);
    final privacy = ref.watch(mySettingsProvider).value?.privacy;
    final friends = ref.watch(closeFriendsProvider).value?.length ?? 0;
    Widget tool(IconData icon, String label, VoidCallback onTap, {bool active = false}) => Padding(
          padding: const EdgeInsets.only(right: Gap.sm),
          child: ActionChip(
            avatar: Icon(icon, size: 18, color: active ? Colors.black : fg),
            label: Text(label, style: TextStyle(color: active ? Colors.black : fg, fontWeight: FontWeight.w600)),
            backgroundColor: active ? Colors.white : Colors.white.withValues(alpha: 0.16),
            side: BorderSide.none,
            onPressed: onTap,
          ),
        );
    return PopScope(
      canPop: _posting || _leaving || !_hasContent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_askLeave());
      },
      child: Scaffold(
        backgroundColor: Color(c.bg),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: fg,
          title: const Text('Text status'),
          actions: [
            IconButton(tooltip: 'Save draft', icon: const Icon(Icons.bookmark_add_outlined), onPressed: _hasContent ? () async {
              if (await _saveDraft() && context.mounted) showSnack(context, 'Draft saved. Find it in My status.');
            } : null),
            IconButton(tooltip: 'Status privacy', icon: const Icon(Icons.lock_outline), onPressed: () => showStatusPrivacySheet(context)),
            TextButton(
              onPressed: _posting || _text.text.trim().isEmpty ? null : _post,
              style: TextButton.styleFrom(foregroundColor: fg),
              child: _posting
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(fg)))
                  : Text(_publishAt == null ? 'Post' : 'Schedule'),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Container(
                  key: _area,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(c.bg), const Color(0xFF0A1A2E)]),
                  ),
                  child: Stack(children: [
                    Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(Gap.xl),
                      child: TextField(
                        controller: _text,
                        autofocus: widget.draft == null,
                        maxLines: null,
                        maxLength: 700,
                        textAlign: TextAlign.center,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: fg, fontSize: 28, fontWeight: FontWeight.w600),
                        cursorColor: fg,
                        decoration: InputDecoration(
                          hintText: 'Type your status…',
                          hintStyle: TextStyle(color: fg.withValues(alpha: 0.6)),
                          border: InputBorder.none,
                          filled: false,
                          counterStyle: TextStyle(color: fg.withValues(alpha: 0.7)),
                        ),
                      ),
                    ),
                    Positioned.fill(child: _stickerLayer(fg)),
                  ]),
                ),
              ),
              if (_stickers.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Gap.xs),
                  child: Text('Drag a sticker to move it · hold to remove', style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12)),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
                child: Row(children: [
                  tool(Icons.poll_rounded, 'Poll', () => _addSticker(StatusStickerKind.poll), active: _stickers.any((s) => s.kind == StatusStickerKind.poll)),
                  tool(Icons.help_outline_rounded, 'Question', () => _addSticker(StatusStickerKind.question), active: _stickers.any((s) => s.kind == StatusStickerKind.question)),
                  tool(Icons.link_rounded, 'Link', () => _addSticker(StatusStickerKind.link), active: _stickers.any((s) => s.kind == StatusStickerKind.link)),
                  tool(Icons.location_on_outlined, 'Location', () => _addSticker(StatusStickerKind.location), active: _stickers.any((s) => s.kind == StatusStickerKind.location)),
                  tool(Icons.music_note_rounded, _audio == null ? 'Audio' : _audio!.name, _pickAudio, active: _audio != null),
                  if (_audio != null) tool(Icons.close_rounded, 'Remove audio', () => setState(() => _audio = null)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                child: Row(children: [
                  Text('COLOUR', style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12, fontWeight: FontWeight.w700)),
                  Gap.w12,
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (var i = 0; i < kStatusColours.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: Gap.sm),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => setState(() => _colour = i),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: Color(kStatusColours[i].bg),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: i == _colour ? 3 : 1),
                                ),
                                child: i == _colour ? Icon(Icons.check, size: 18, color: Color(kStatusColours[i].fg)) : null,
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ]),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
                child: Row(children: [
                  _AudienceChip(
                    icon: Icons.lock_outline,
                    label: privacy == null ? 'Status privacy' : 'Status (${statusPrivacyLabel(privacy)})',
                    selected: !_closeFriends,
                    onTap: () {
                      if (_closeFriends) {
                        setState(() => _closeFriends = false);
                      } else {
                        showStatusPrivacySheet(context);
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _AudienceChip(
                    icon: Icons.star_rounded,
                    iconColor: kCloseFriendsGreen,
                    label: _closeFriends && friends > 0 ? 'Close friends ($friends)' : 'Close friends',
                    selected: _closeFriends,
                    onTap: _closeFriendsTap,
                    onLongPress: () async {
                      final picked = await editCloseFriends(context, ref);
                      if (picked != null && mounted) setState(() => _closeFriends = picked.isNotEmpty);
                    },
                  ),
                  const SizedBox(width: 8),
                  _AudienceChip(
                    icon: Icons.schedule_rounded,
                    label: _publishAt == null ? 'Post later' : scheduleLabel(_publishAt!),
                    selected: _publishAt != null,
                    onTap: _schedule,
                    onLongPress: _publishAt == null ? null : () => setState(() => _publishAt = null),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A photo or video handed to the editor; [length] when already known.
typedef StatusPick = ({File file, bool isVideo, Duration? length});

/// The picker and editor sending into a chat instead of to status: the same
/// screens (grid, numbered picks, edit tools, caption), then the chat.
class ChatMediaTarget {
  const ChatMediaTarget({required this.chatId, required this.title, this.replyTo, this.statusReply});
  final String chatId;

  /// Who it goes to, shown on the send row.
  final String title;
  final ChatMessage? replyTo;
  /// Replying to a status with this media (the first item carries it).
  final Map<String, dynamic>? statusReply;
}

/// Photo or video status editor (WhatsApp): close, editing tools, video
/// play/pause with length and size, caption, audience chips and send.
/// Takes one or several items; each keeps its own edits (crop, drawing,
/// text, stickers, @mentions, mute, trim, caption) and the thumbnail strip
/// switches between them. Photo edits are burned into the uploaded image;
/// video edits upload as a transparent layer.
class StatusMediaComposer extends ConsumerStatefulWidget {
  StatusMediaComposer({super.key, required File file, required bool isVideo, this.initialCaption, this.resharedFrom, this.chat})
      : items = [(file: file, isVideo: isVideo, length: null)],
        draft = null,
        draftFiles = const [];
  const StatusMediaComposer.many({super.key, required this.items, this.chat})
      : initialCaption = null,
        resharedFrom = null,
        draft = null,
        draftFiles = const [];

  /// Carry on with a saved draft; [files] are working copies of its files
  /// (see StatusDraftStore.copyToTemp).
  StatusMediaComposer.fromDraft({super.key, required StatusDraft this.draft, required this.draftFiles})
      : items = [
          for (final m in draft.data['items'] as List)
            (file: draftFiles[(m as Map)['src'] as int], isVideo: m['isVideo'] == true, length: null),
        ],
        initialCaption = null,
        resharedFrom = null,
        chat = null;
  final StatusDraft? draft;
  final List<File> draftFiles;
  final List<StatusPick> items;

  /// Reshare: the original's caption, editable before posting.
  final String? initialCaption;

  /// Reshare: the status this reposts (its owner is told).
  final String? resharedFrom;

  /// Set: send these to that chat (an album when several), not to status.
  final ChatMediaTarget? chat;

  @override
  ConsumerState<StatusMediaComposer> createState() => _StatusMediaComposerState();
}

class _Stroke {
  _Stroke(this.color, this.width);
  final Color color;
  final double width;
  final List<Offset> points = [];
}

class _TextLayer {
  _TextLayer(this.text, this.color, this.offset, {this.sticker = false, this.mentionUid, this.gif, this.pic, this.iv});
  String text;
  Color color;
  Offset offset;
  final bool sticker;
  /// A GIF or one of my stickers: a picture burned into the status (a still
  /// frame; the clip itself does not animate in the posted image).
  final Gif? gif;
  final Sticker? pic;
  /// A poll, question, link or place: stays live for viewers, so it is not
  /// burned into the picture (see StatusInteractiveLayer).
  final StatusSticker? iv;
  /// Text that can be reworded by tapping it.
  bool get editable => !sticker && mentionUid == null && gif == null && pic == null && iv == null;
  Map<String, dynamic> toJson(Size box, {required bool fractions}) => {
        'text': text,
        'color': color.toARGB32(),
        'x': fractions ? offset.dx : offset.dx / box.width,
        'y': fractions ? offset.dy : offset.dy / box.height,
        'scale': scale,
        'rot': rotation,
        'sticker': sticker,
        'mention': mentionUid,
        if (gif != null) 'gif': gif!.toMessageMap(),
        if (pic != null) 'pic': pic!.toMessageMap(),
        if (iv != null) 'iv': iv!.toMap(),
      };
  /// [offset] holds fractions of the picture until it is shown (see
  /// _StatusMediaComposerState._denormalize).
  static _TextLayer fromJson(Map<String, dynamic> m) {
    double d(Object? v) => v is num ? v.toDouble() : 0;
    final gifMap = m['gif'] is Map ? Map<String, dynamic>.from(m['gif'] as Map) : null;
    final picMap = m['pic'] is Map ? Map<String, dynamic>.from(m['pic'] as Map) : null;
    return _TextLayer(
      m['text'] as String? ?? '',
      Color((m['color'] as num?)?.toInt() ?? 0xFFFFFFFF),
      Offset(d(m['x']), d(m['y'])),
      sticker: m['sticker'] == true,
      mentionUid: m['mention'] as String?,
      gif: Gif.fromMessageMap(gifMap),
      pic: Sticker.fromMessageMap(picMap),
      iv: StatusSticker.tryParse(m['iv']),
    )
      ..scale = d(m['scale']) <= 0 ? 1 : d(m['scale'])
      ..rotation = d(m['rot']);
  }

  /// Set for an "@Name" tag; removing the layer removes the mention.
  final String? mentionUid;
  double scale = 1;
  double rotation = 0;
  // Gesture start values.
  double _startScale = 1;
  double _startRotation = 0;
}

/// One item's editing state, kept while the user moves between items.
class _EditItem {
  _EditItem(this.source, this.isVideo, this.length) : file = source;
  final File source;
  final bool isVideo;

  /// The photo shown and uploaded (replaced by crops).
  File file;
  Duration? length;
  bool cropped = false;
  bool muted = false;
  final List<_Stroke> strokes = [];
  final List<_TextLayer> texts = [];
  Duration trimStart = Duration.zero;
  Duration? trimEnd;
  List<Uint8List> frames = const [];
  Uint8List? thumb;
  int? sizeBytes;
  String caption = '';

  /// The picture's size on screen the last time it was shown; poll, link and
  /// other live stickers are stored relative to it.
  Size? boxSize;

  /// Background audio for a photo (status only).
  StatusAudioChoice? audio;

  /// Restored from a draft: layer and stroke positions are still fractions of
  /// the picture until it is shown and its size is known.
  bool needsDenorm = false;

  /// Edits flattened when the user last left this item (photo PNG, or the
  /// video's transparent overlay). Re-captured whenever it is shown again.
  File? rendered;

  /// Something burned into the picture (live stickers are kept apart).
  bool get edited => strokes.isNotEmpty || texts.any((t) => t.iv == null);
  bool get hasDraftContent => strokes.isNotEmpty || texts.isNotEmpty || audio != null || caption.trim().isNotEmpty;

  List<StatusMention> get mentions => [
        for (final t in texts)
          if (t.mentionUid != null) (uid: t.mentionUid!, name: t.text.replaceFirst('@', '')),
      ];
}

class _StatusMediaComposerState extends ConsumerState<StatusMediaComposer> {
  final _caption = TextEditingController();
  final _canvasKey = GlobalKey();
  final _overlayKey = GlobalKey();
  VideoPlayerController? _video;
  bool _posting = false;
  /// Chat only: the one photo or video can be opened once by the recipient.
  bool _viewOnce = false;

  /// Chat only, one photo or video: send it sharper (HD) for this send.
  bool _hd = false;
  bool _closeFriends = false;

  /// "Post later": when it goes up (null: now).
  DateTime? _publishAt;

  /// The saved draft this started from, replaced when saved again.
  String? _draftId;
  bool _leaving = false;
  bool _drawing = false;
  Color _pen = Colors.white;

  static const _maxItems = 30;
  late final List<_EditItem> _items = [for (final p in widget.items) _EditItem(p.file, p.isVideo, p.length)];
  int _i = 0;
  _EditItem get _cur => _items[_i];

  // Swipe on the media to move between items (ignored while a text,
  // sticker or drawing gesture is in progress).
  Offset? _swipeFrom;
  DateTime? _swipeAt;
  bool _layerGesture = false;

  /// +1 when the last switch went forward (slide direction).
  int _direction = 1;

  // The shown item's state (the editing code below works on these).
  bool get _isVideo => _cur.isVideo;
  File get _file => _cur.file;
  set _file(File v) => _cur.file = v;
  bool get _cropped => _cur.cropped;
  set _cropped(bool v) => _cur.cropped = v;
  bool get _muted => _cur.muted;
  set _muted(bool v) => _cur.muted = v;
  int? get _sizeBytes => _cur.sizeBytes;
  List<_Stroke> get _strokes => _cur.strokes;
  List<_TextLayer> get _texts => _cur.texts;
  List<Uint8List> get _frames => _cur.frames;
  Duration get _trimStart => _cur.trimStart;
  set _trimStart(Duration v) => _cur.trimStart = v;
  Duration? get _trimEnd => _cur.trimEnd;
  set _trimEnd(Duration? v) => _cur.trimEnd = v;

  /// Status videos are up to 1 min 30 s; chat videos are not cut by default.
  Duration get _maxVideo => widget.chat == null ? StatusItem.maxVideo : const Duration(minutes: 30);
  static const _palette = [Colors.white, Colors.black, Color(0xFFE84343), Color(0xFFF59E0B), Color(0xFF22C55E), Color(0xFF3E92CC), Color(0xFF8E5CD9)];

  bool get _edited => _cur.edited;

  List<StatusMention> get _mentions => _cur.mentions;

  Duration get _videoLength => _video?.value.duration ?? _cur.length ?? Duration.zero;
  Duration get _end => _trimEnd ?? _videoLength;

  @override
  void initState() {
    super.initState();
    final caption = widget.initialCaption;
    if (caption != null && caption.isNotEmpty) _items.first.caption = caption;
    final draft = widget.draft;
    if (draft != null) _restore(draft);
    _loadCurrent();
    _probe(_items.skip(1));
  }

  @override
  void dispose() {
    _caption.dispose();
    _video?.removeListener(_onVideoTick);
    _video?.dispose();
    super.dispose();
  }

  /// Show the current item: size label, and for videos a looping player
  /// over the selected (trimmed) part plus the trim strip frames.
  void _loadCurrent() {
    final item = _cur;
    _caption.text = item.caption;
    _denormalize(item);
    if (item.sizeBytes == null) {
      item.file.length().then((v) => mounted ? setState(() => item.sizeBytes = v) : null).catchError((_) {});
    }
    if (!item.isVideo) return;
    final c = VideoPlayerController.file(item.source);
    _video = c;
    c.addListener(_onVideoTick);
    c.initialize().then((_) async {
      if (!mounted || !identical(_video, c)) return;
      final length = c.value.duration;
      item.length = length;
      item.trimEnd ??= length > _maxVideo ? _maxVideo : length;
      await c.setLooping(true);
      await c.setVolume(item.muted ? 0 : 1);
      if (item.trimStart > Duration.zero) await c.seekTo(item.trimStart);
      if (!mounted || !identical(_video, c)) return;
      await c.play();
      setState(() {});
      if (VideoEdit.supported && item.frames.isEmpty) {
        VideoEdit.thumbnails(item.source.path, count: 10).then((f) => mounted ? setState(() => item.frames = f) : null).catchError((_) {});
      }
    }).catchError((_) {});
  }

  void _onVideoTick() {
    final v = _video;
    if (v == null) return;
    // Play only the selected part, looping.
    if (_trimEnd != null && v.value.isPlaying && (v.value.position >= _end || v.value.position < _trimStart - const Duration(milliseconds: 300))) {
      v.seekTo(_trimStart);
    }
    if (mounted) setState(() {});
  }

  /// Videos not shown yet: read their length (for the 1:30 cut) and a
  /// thumbnail for the strip.
  Future<void> _probe(Iterable<_EditItem> items) async {
    for (final item in items.where((i) => i.isVideo).toList()) {
      if (item.length == null) {
        final c = VideoPlayerController.file(item.source);
        try {
          await c.initialize();
          item.length = c.value.duration;
        } catch (_) {
        } finally {
          await c.dispose();
        }
      }
      final len = item.length;
      if (len != null) item.trimEnd ??= len > _maxVideo ? _maxVideo : len;
      if (VideoEdit.supported && item.thumb == null) {
        try {
          final f = await VideoEdit.thumbnails(item.source.path, count: 1, height: 160);
          if (f.isNotEmpty) item.thumb = f.first;
        } catch (_) {}
      }
      if (mounted) setState(() {});
    }
  }

  /// Save the shown item's caption and flatten its edits while it is still
  /// on screen (rendering needs the visible canvas).
  Future<void> _capture() async {
    final item = _cur;
    item.caption = _caption.text;
    _measure(item);
    if (!item.edited) {
      item.rendered = null;
      return;
    }
    if (_drawing) setState(() => _drawing = false);
    await WidgetsBinding.instance.endOfFrame;
    item.rendered = item.isVideo ? await _renderOverlay() : await _renderEdits();
  }

  /// Show item [j] (thumbnail tap).
  Future<void> _select(int j, {bool force = false}) async {
    if (j == _i || (_posting && !force) || j < 0 || j >= _items.length) return;
    await _capture();
    final old = _video;
    _video = null;
    old?.removeListener(_onVideoTick);
    await old?.dispose();
    if (!mounted) return;
    setState(() {
      _direction = j > _i ? 1 : -1;
      _i = j;
      _drawing = false;
    });
    _loadCurrent();
  }

  void _swipeDown(PointerDownEvent e) {
    _swipeFrom = e.position;
    _swipeAt = DateTime.now();
    _layerGesture = false;
  }

  /// A quick, mostly horizontal swipe: right = previous, left = next.
  void _swipeUp(PointerUpEvent e) {
    final from = _swipeFrom;
    final at = _swipeAt;
    _swipeFrom = null;
    if (from == null || at == null || _drawing || _layerGesture || _items.length < 2) return;
    final d = e.position - from;
    final fast = DateTime.now().difference(at) < const Duration(milliseconds: 600);
    if (d.dx.abs() < 60 || d.dx.abs() < d.dy.abs() * 2 || !fast) return;
    HapticFeedback.selectionClick();
    _select(d.dx > 0 ? _i - 1 : _i + 1);
  }

  /// Drop the shown item; closing the editor when it was the only one.
  Future<void> _removeCurrent() async {
    if (_posting) return;
    if (_items.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    final old = _video;
    _video = null;
    old?.removeListener(_onVideoTick);
    await old?.dispose();
    if (!mounted) return;
    setState(() {
      _items.removeAt(_i);
      if (_i >= _items.length) _i = _items.length - 1;
      _drawing = false;
    });
    _loadCurrent();
  }

  /// The edited photo as a PNG file (only when something was changed).
  Future<File> _renderEdits() async {
    final boundary = _canvasKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ratio = MediaQuery.devicePixelRatioOf(context) * 1.5;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('${(await getTemporaryDirectory()).path}/status_${DateTime.now().millisecondsSinceEpoch}.png');
    await out.writeAsBytes(data!.buffer.asUint8List());
    return out;
  }

  /// The drawing/text layer of a video as a transparent PNG at ~1080 px wide.
  Future<File?> _renderOverlay() async {
    if (!_edited) return null;
    final boundary = _overlayKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || boundary.size.width == 0) return null;
    final image = await boundary.toImage(pixelRatio: (1080 / boundary.size.width).clamp(1.0, 4.0));
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('${(await getTemporaryDirectory()).path}/status_overlay_${DateTime.now().millisecondsSinceEpoch}.png');
    await out.writeAsBytes(data!.buffer.asUint8List());
    return out;
  }

  Size _boxSize() => (_isVideo ? _overlayKey : _canvasKey).currentContext?.size ?? const Size(300, 400);

  /// Remember how big the shown picture is (live stickers are saved as
  /// fractions of it).
  void _measure(_EditItem item) {
    if (!identical(item, _cur) || item.needsDenorm) return;
    final s = (item.isVideo ? _overlayKey : _canvasKey).currentContext?.size;
    if (s != null && !s.isEmpty) item.boxSize = s;
  }

  /// A position as a fraction of the picture (still one after a draft is
  /// restored and before the picture was shown).
  Offset _fraction(_EditItem item, Offset o) {
    if (item.needsDenorm) return o;
    final b = item.boxSize;
    return b == null || b.isEmpty ? Offset.zero : Offset(o.dx / b.width, o.dy / b.height);
  }

  /// Restored layers hold fractions; turn them into pixels once the picture
  /// is on screen and its size is known.
  void _denormalize(_EditItem item, [int tries = 0]) {
    if (!item.needsDenorm) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_cur, item) || !item.needsDenorm) return;
      final s = (item.isVideo ? _overlayKey : _canvasKey).currentContext?.size;
      if (s == null || s.isEmpty) {
        if (tries < 60) Future<void>.delayed(const Duration(milliseconds: 100), () => _denormalize(item, tries + 1));
        return;
      }
      setState(() {
        for (final t in item.texts) {
          t.offset = Offset(t.offset.dx * s.width, t.offset.dy * s.height);
        }
        for (final st in item.strokes) {
          for (var i = 0; i < st.points.length; i++) {
            st.points[i] = Offset(st.points[i].dx * s.width, st.points[i].dy * s.height);
          }
        }
        item.boxSize = s;
        item.needsDenorm = false;
      });
    });
  }

  /// Live stickers of [item] as stored on the status.
  List<StatusSticker> _liveStickers(_EditItem item) => [
        for (final t in item.texts)
          if (t.iv != null)
            () {
              final o = _fraction(item, t.offset);
              final b = item.boxSize;
              final aspect = b == null || b.isEmpty ? null : b.width / b.height;
              // Width as a fraction of the picture; before it was shown, the
              // saved scale already is relative (see toJson).
              final w = b == null || b.isEmpty ? t.scale * 0.7 : t.scale * kStickerBaseWidth / b.width;
              return t.iv!.placed(x: o.dx, y: o.dy, w: w, rotation: t.rotation, aspect: aspect);
            }(),
      ];

  // ── Draft ──

  bool get _hasContent => _caption.text.trim().isNotEmpty || _items.any((i) => i.hasDraftContent);

  Map<String, dynamic> _stateToJson(List<File> files) {
    int add(File f) {
      files.add(f);
      return files.length - 1;
    }

    return {
      'closeFriends': _closeFriends,
      'items': [
        for (final item in _items)
          () {
            final b = item.boxSize ?? const Size(1, 1);
            final frac = item.needsDenorm;
            return {
              'src': add(item.source),
              if (item.cropped) 'cur': add(item.file),
              'isVideo': item.isVideo,
              'cropped': item.cropped,
              'caption': identical(item, _cur) ? _caption.text : item.caption,
              'muted': item.muted,
              'trimStartMs': item.trimStart.inMilliseconds,
              'trimEndMs': item.trimEnd?.inMilliseconds,
              'strokes': [
                for (final s in item.strokes)
                  {
                    'c': s.color.toARGB32(),
                    'w': s.width,
                    'p': [
                      for (final p in s.points) [frac ? p.dx : p.dx / b.width, frac ? p.dy : p.dy / b.height],
                    ],
                  },
              ],
              'layers': [for (final t in item.texts) t.toJson(b, fractions: frac)],
              if (item.audio != null)
                'audio': {'file': add(item.audio!.file), 'name': item.audio!.name, 'startMs': item.audio!.startMs, 'clipMs': item.audio!.clipMs},
            };
          }(),
      ],
    };
  }

  void _restore(StatusDraft draft) {
    _draftId = draft.id;
    _closeFriends = draft.data['closeFriends'] == true;
    final list = draft.data['items'] as List;
    for (var i = 0; i < list.length && i < _items.length; i++) {
      final m = Map<String, dynamic>.from(list[i] as Map);
      final item = _items[i];
      if (m['cur'] is int) {
        item.file = widget.draftFiles[m['cur'] as int];
        item.cropped = true;
      }
      item.caption = m['caption'] as String? ?? '';
      item.muted = m['muted'] == true;
      item.trimStart = Duration(milliseconds: (m['trimStartMs'] as num?)?.toInt() ?? 0);
      if (m['trimEndMs'] is num) item.trimEnd = Duration(milliseconds: (m['trimEndMs'] as num).toInt());
      for (final s in (m['strokes'] as List? ?? const [])) {
        final sm = Map<String, dynamic>.from(s as Map);
        final stroke = _Stroke(Color((sm['c'] as num?)?.toInt() ?? 0xFFFFFFFF), (sm['w'] as num?)?.toDouble() ?? 6);
        for (final p in (sm['p'] as List? ?? const [])) {
          final xy = p as List;
          stroke.points.add(Offset((xy[0] as num).toDouble(), (xy[1] as num).toDouble()));
        }
        item.strokes.add(stroke);
      }
      for (final l in (m['layers'] as List? ?? const [])) {
        item.texts.add(_TextLayer.fromJson(Map<String, dynamic>.from(l as Map)));
      }
      final a = m['audio'];
      if (a is Map && a['file'] is int) {
        item.audio = StatusAudioChoice(
          file: widget.draftFiles[a['file'] as int],
          name: a['name'] as String? ?? 'Audio',
          startMs: (a['startMs'] as num?)?.toInt() ?? 0,
          clipMs: (a['clipMs'] as num?)?.toInt() ?? 15000,
        );
      }
      item.needsDenorm = item.texts.isNotEmpty || item.strokes.isNotEmpty;
    }
  }

  /// Save what is in the editor on this phone (not uploaded).
  Future<bool> _saveDraft() async {
    try {
      _cur.caption = _caption.text;
      _measure(_cur);
      final files = <File>[];
      final data = _stateToJson(files);
      await ref.read(statusDraftStoreProvider).save(id: _draftId, kind: 'media', data: data, files: files);
      ref.invalidate(statusDraftsProvider);
      return true;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    }
  }

  /// Back or close with something edited: keep it as a draft?
  Future<void> _askLeave() async {
    final v = await showChoiceSheet<String>(
      context,
      title: 'Save draft?',
      message: 'Keep this status on your phone to finish later.',
      choices: const [
        Choice('save', 'Save draft', icon: Icons.bookmark_add_outlined),
        Choice('discard', 'Discard', icon: Icons.delete_outline_rounded, destructive: true),
      ],
    );
    if (v == null || !mounted) return;
    if (v == 'save' && !await _saveDraft()) return;
    if (!mounted) return;
    if (v == 'save') showSnack(context, 'Draft saved. Find it in My status.');
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _saveDraftTap() async {
    if (_posting || !await _saveDraft() || !mounted) return;
    showSnack(context, 'Draft saved. Find it in My status.');
  }

  // ── Audio, schedule, live stickers ──

  Future<void> _pickAudio() async {
    setState(() => _drawing = false);
    _video?.pause();
    try {
      final choice = await pickStatusAudio(context);
      if (choice != null && mounted) setState(() => _cur.audio = choice);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _schedule() async {
    if (_publishAt != null) {
      final v = await showChoiceSheet<String>(
        context,
        title: 'Posting ${scheduleLabel(_publishAt!)}',
        choices: const [
          Choice('change', 'Change time', icon: Icons.schedule_rounded),
          Choice('now', 'Post now instead', icon: Icons.send_rounded),
        ],
      );
      if (v == 'now') setState(() => _publishAt = null);
      if (v != 'change') return;
    }
    if (!mounted) return;
    final at = await showScheduleSheet(context, initial: _publishAt);
    if (at != null && mounted) setState(() => _publishAt = at);
  }

  Future<void> _addInteractive(StatusStickerKind kind) async {
    if (_texts.any((t) => t.iv?.kind == kind)) {
      showSnack(context, switch (kind) {
        StatusStickerKind.poll => 'A status can have one poll.',
        StatusStickerKind.question => 'A status can have one question.',
        StatusStickerKind.link => 'A status can have one link.',
        StatusStickerKind.location => 'A status can have one location.',
      });
      return;
    }
    final sticker = kind == StatusStickerKind.location ? await pickLocationSticker(context) : await showCreateStickerSheet(context, kind);
    if (sticker == null || !mounted) return;
    final box = _boxSize();
    final y = switch (kind) {
      StatusStickerKind.poll || StatusStickerKind.question => box.height * 0.4,
      StatusStickerKind.link => box.height * 0.72,
      StatusStickerKind.location => box.height * 0.8,
    };
    setState(() => _texts.add(_TextLayer('', Colors.white, Offset((box.width - kStickerBaseWidth) / 2, y), iv: sticker)));
  }

  /// Upload settings for one item (its edits already flattened).
  StatusBatchItem _toUpload(_EditItem item) {
    final len = item.length;
    final end = item.trimEnd ?? len;
    final cut = item.isVideo && len != null && end != null && (item.trimStart > Duration.zero || end < len - const Duration(milliseconds: 100));
    final caption = item.caption.trim();
    return (
      file: item.isVideo ? item.source : (item.edited && item.rendered != null ? item.rendered! : item.file),
      isVideo: item.isVideo,
      caption: caption.isEmpty ? null : caption,
      durationMs: item.isVideo && end != null ? (end - item.trimStart).inMilliseconds : null,
      trimStart: cut ? item.trimStart : null,
      trimEnd: cut ? end : null,
      overlay: item.isVideo && item.edited ? item.rendered : null,
      muted: item.isVideo && item.muted,
      mentions: item.mentions,
      extras: StatusExtras(
        stickers: _liveStickers(item),
        audio: item.isVideo ? null : item.audio?.file,
        audioName: item.isVideo ? null : item.audio?.name,
        audioStartMs: item.isVideo ? null : item.audio?.startMs,
        audioMs: item.isVideo ? null : item.audio?.clipMs,
      ),
    );
  }

  /// Send: the shown item's edits are flattened here (they need this
  /// screen; the others were flattened when left), then the editor closes
  /// and every item uploads in the background, trims included.
  Future<void> _post() async {
    if (_posting) return; // one post per Send, however many taps
    setState(() {
      _posting = true;
      _drawing = false;
    });
    final uploads = ref.read(statusUploadsProvider.notifier);
    try {
      final at = _publishAt;
      final problem = at == null ? null : scheduleProblem(at);
      if (widget.chat == null && problem != null) {
        setState(() => _posting = false);
        showSnack(context, problem);
        return;
      }
      // Items restored from a draft that were never shown still hold
      // fractions: show each once so their layers get real positions.
      for (var j = 0; j < _items.length; j++) {
        if (j == _i || !_items[j].needsDenorm) continue;
        await _select(j, force: true);
        for (var n = 0; n < 40 && _items[j].needsDenorm && mounted; n++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      if (!mounted) return;
      await _capture();
      if (!mounted) return;
      _video?.pause();
      final batch = [for (final item in _items) _toUpload(item)];
      final target = widget.chat;
      if (target != null) {
        final queue = ref.read(uploadQueueProvider.notifier);
        if (!closeEditor(context, true)) throw StateError('The editor could not close.');
        unawaited(_sendToChat(queue, target, batch, viewOnce: _canViewOnce && _viewOnce, hd: _canHd && _hd));
        return;
      }
      final closeFriends = _closeFriends;
      if (!closeEditor(context)) {
        throw StateError('The status editor could not close.');
      }
      uploads.postMediaBatch(batch, closeFriends: closeFriends, publishAt: at, resharedFrom: widget.resharedFrom);
      // The files the upload uses are working copies, so the draft can go.
      final draftId = _draftId;
      if (draftId != null) {
        unawaited(ref.read(statusDraftStoreProvider).delete(draftId).then((_) => ref.invalidate(statusDraftsProvider)));
      }
      return;
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  /// Chat: every item as its own message, one album when there are several
  /// (one grid bubble). Video cuts are made first, in the background.
  static Future<void> _sendToChat(UploadQueue queue, ChatMediaTarget target, List<StatusBatchItem> batch, {bool viewOnce = false, bool hd = false}) async {
    final album = batch.length > 1 ? const Uuid().v4() : null;
    for (var i = 0; i < batch.length; i++) {
      final item = batch[i];
      var file = item.file;
      if (item.isVideo && item.trimEnd != null) {
        try {
          file = await VideoEdit.trim(file.path, item.trimStart ?? Duration.zero, item.trimEnd!);
        } catch (_) {}
      }
      unawaited(queue.enqueue(
        chatId: target.chatId,
        file: file,
        type: item.isVideo ? MessageType.video : MessageType.image,
        caption: item.caption,
        durationMs: item.durationMs,
        replyTo: i == 0 ? target.replyTo : null,
        statusReply: i == 0 ? target.statusReply : null,
        albumId: album,
        // Only ever a single photo or video (rules refuse it in an album).
        viewOnce: viewOnce && batch.length == 1,
        hd: hd ? true : null,
      ));
    }
  }

  /// "View once" is for one photo or video sent to a chat, not in a group's
  /// hidden or anonymous mode and not as a status reply.
  bool get _canViewOnce {
    final chat = widget.chat;
    if (chat == null || chat.statusReply != null || _items.length != 1) return false;
    final mode = ref.read(chatSendModeProvider(chat.chatId));
    return mode.audience == null && !mode.anonymous;
  }
  /// HD is offered for a single photo or video sent to a chat.
  bool get _canHd => widget.chat != null && _items.length == 1;

  /// The "HD" pill: this send keeps more detail (photos up to 4096 px, videos
  /// as recorded) and uses more data.
  Widget _hdButton() {
    final on = _hd;
    return Tooltip(
      message: on ? 'HD is on' : 'Send in HD',
      child: Semantics(
        button: true,
        toggled: on,
        label: 'HD',
        child: GestureDetector(
          onTap: _posting
              ? null
              : () {
                  setState(() => _hd = !_hd);
                  showSnack(context, _hd ? 'HD: sharper, but uses more data.' : DataSaver.instance.ultra ? 'Using the least possible data.' : 'Standard quality.');
                },
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: on ? Colors.white : Colors.transparent,
              border: Border.all(color: Colors.white, width: 1.8),
            ),
            child: Text('HD', style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
          ),
        ),
      ),
    );
  }

  /// The "1" button: the recipient can open this once (WhatsApp).
  Widget _viewOnceButton() {
    final on = _viewOnce;
    return Tooltip(
      message: on ? 'View once is on' : 'View once',
      child: Semantics(
        button: true,
        toggled: on,
        label: 'View once',
        child: GestureDetector(
          onTap: _posting
              ? null
              : () {
                  setState(() => _viewOnce = !_viewOnce);
                  if (_viewOnce) showSnack(context, 'View once: ${widget.chat!.title} can open it one time.');
                },
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? Colors.white : Colors.transparent,
              border: Border.all(color: Colors.white, width: 1.8),
            ),
            child: Text('1', style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
        ),
      ),
    );
  }
  /// Gallery button / "+" tile: add more photos and videos to this post.
  /// They join the strip with the full editing tools; the first new one is
  /// shown.
  Future<void> _addMore() async {
    if (_posting) return;
    final room = _maxItems - _items.length;
    if (room <= 0) {
      showSnack(context, 'You can post up to $_maxItems at a time.');
      return;
    }
    _video?.pause();
    final picked = await ImagePicker().pickMultipleMedia(maxWidth: 2048, imageQuality: 90, limit: room);
    if (picked.isEmpty || !mounted) {
      _video?.play();
      return;
    }
    bool isVideo(XFile x) =>
        (x.mimeType ?? '').startsWith('video/') ||
        const {'mp4', 'mov', 'm4v', '3gp', 'webm', 'mkv'}.contains(x.path.split('.').last.toLowerCase());
    final added = [for (final x in picked.take(room)) _EditItem(File(x.path), isVideo(x), null)];
    final first = _items.length;
    setState(() => _items.addAll(added));
    unawaited(_probe(added));
    await _select(first);
  }

  /// "@" tool: tag contacts. Each becomes a movable "@Name" label, and they
  /// can see the status even if they are outside the usual audience.
  /// Round white send button ([size] points).
  Widget _sendButton(double size) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _posting ? null : _post,
          child: SizedBox(
            width: size,
            height: size,
            child: _posting
                ? Padding(padding: EdgeInsets.all(size * 0.28), child: const CircularProgressIndicator(strokeWidth: 2.2, color: Colors.black))
                : Icon(_publishAt != null && widget.chat == null ? Icons.schedule_send_rounded : Icons.send_rounded, color: Colors.black, size: size * 0.48),
          ),
        ),
      );

  Future<void> _mention() async {
    setState(() => _drawing = false);
    final current = _mentions.map((m) => m.uid).toList();
    final picked = await pickContacts(context, title: 'Mention', initial: current);
    if (picked == null || !mounted) return;
    final box = (_isVideo ? _overlayKey : _canvasKey).currentContext?.size ?? const Size(300, 400);
    setState(() {
      _texts.removeWhere((t) => t.mentionUid != null && !picked.contains(t.mentionUid));
      var row = 0;
      for (final uid in picked.where((u) => !current.contains(u))) {
        final name = ref.read(displayNameProvider(uid));
        _texts.add(_TextLayer('@$name', Colors.white, Offset(box.width / 2 - 70, box.height * 0.62 + 44.0 * row++), mentionUid: uid));
      }
    });
  }

  Future<void> _toggleMute() async {
    final v = _video;
    if (v == null) return;
    setState(() => _muted = !_muted);
    await v.setVolume(_muted ? 0 : 1);
  }

  Future<void> _addText() async {
    setState(() => _drawing = false);
    final text = await _textEditor(context, initial: '', color: _pen);
    if (text == null || text.trim().isEmpty || !mounted) return;
    final box = (_isVideo ? _overlayKey : _canvasKey).currentContext?.size ?? const Size(300, 400);
    setState(() => _texts.add(_TextLayer(text.trim(), _pen, Offset(box.width / 2 - 60, box.height / 2 - 20))));
  }

  /// Native crop with free and preset ratios and rotation. Edits drawn
  /// before are dropped, because the picture under them changes.
  Future<void> _crop() async {
    setState(() => _drawing = false);
    if (_strokes.isNotEmpty || _texts.isNotEmpty) {
      final ok = await confirm(context, title: 'Crop photo?', message: 'Your drawing, text and stickers will be removed.', confirmLabel: 'Crop');
      if (!ok) return;
    }
    if (!mounted) return;
    final accent = Theme.of(context).colorScheme.primary;
    final out = await ImageCropper().cropImage(
      sourcePath: _file.path,
      compressQuality: 92,
      uiSettings: [
        IOSUiSettings(
          title: 'Crop',
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
        AndroidUiSettings(
          toolbarTitle: 'Crop',
          toolbarColor: Colors.black,
          toolbarWidgetColor: Colors.white,
          backgroundColor: Colors.black,
          activeControlsWidgetColor: accent,
          lockAspectRatio: false,
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
      ],
    );
    if (out == null || !mounted) return;
    setState(() {
      _file = File(out.path);
      _cropped = true;
      _strokes.clear();
      _texts.clear();
    });
  }

  /// The sticker tray: emoji, my stickers, GIFs, and (status only) live
  /// stickers: poll, question, link and location.
  Future<void> _addSticker() async {
    setState(() => _drawing = false);
    final picked = await showAppSheet<_TrayPick>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _StickerTray(live: widget.chat == null),
    );
    if (picked == null || !mounted) return;
    final box = _boxSize();
    final emoji = picked.emoji;
    final sticker = picked.sticker;
    final gif = picked.gif;
    final kind = picked.kind;
    if (emoji != null) {
      setState(() => _texts.add(_TextLayer(emoji, Colors.white, Offset(box.width / 2 - 40, box.height / 2 - 40), sticker: true)));
    } else if (sticker != null) {
      setState(() => _texts.add(_TextLayer('', Colors.white, Offset(box.width / 2 - 75, box.height / 2 - 75), pic: sticker)));
    } else if (gif != null) {
      setState(() => _texts.add(_TextLayer('', Colors.white, Offset(box.width / 2 - 90, box.height / 2 - 90 / gif.aspectRatio / 2), gif: gif)));
    } else if (kind != null) {
      await _addInteractive(kind);
    }
  }

  /// Close friends: my own list (not a status privacy list). The first
  /// time, the list is made right here.
  Future<void> _closeFriendsTap() async {
    if (_closeFriends) {
      setState(() => _closeFriends = false);
      return;
    }
    var list = ref.read(closeFriendsProvider).value ?? const <String>[];
    if (list.isEmpty) {
      final picked = await editCloseFriends(context, ref);
      if (picked == null || picked.isEmpty) return;
      list = picked;
    }
    if (mounted) setState(() => _closeFriends = true);
  }

  Future<void> _editCloseFriends() async {
    final picked = await editCloseFriends(context, ref);
    if (picked != null && mounted) setState(() => _closeFriends = picked.isNotEmpty);
  }

  String _sizeLabel(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).round()} KB';

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final privacy = ref.watch(mySettingsProvider).value?.privacy;
    final top = MediaQuery.paddingOf(context).top;
    final friends = ref.watch(closeFriendsProvider).value?.length ?? 0;

    // Drawing, text, stickers and @mentions: burned into photos, uploaded
    // as a transparent layer over videos.
    Widget layerBox(_TextLayer t) =>
        Positioned(
          left: t.offset.dx,
          top: t.offset.dy,
          child: GestureDetector(
            // Drag to move, pinch to resize, twist to rotate.
            onScaleStart: _drawing
                ? null
                : (_) {
                    _layerGesture = true;
                    t._startScale = t.scale;
                    t._startRotation = t.rotation;
                  },
            onScaleUpdate: _drawing
                ? null
                : (d) => setState(() {
                      t.offset += d.focalPointDelta;
                      t.scale = (t._startScale * d.scale).clamp(0.4, 5.0);
                      t.rotation = t._startRotation + d.rotation;
                    }),
            onTap: _drawing || !t.editable
                ? null
                : () async {
                    final next = await _textEditor(context, initial: t.text, color: t.color);
                    if (!mounted || next == null) return;
                    setState(() => next.trim().isEmpty ? _texts.remove(t) : t.text = next.trim());
                  },
            onLongPress: _drawing ? null : () => setState(() => _texts.remove(t)),
            child: Transform.rotate(
              angle: t.rotation,
              child: Transform.scale(scale: t.scale, child: _LayerText(layer: t)),
            ),
          ),
        );
    // Live stickers (poll, question, link, place) stay out of the picture
    // that is flattened and uploaded; viewers get them as live widgets.
    final live = Stack(children: [for (final t in _texts.where((t) => t.iv != null)) layerBox(t)]);
    final overlay = Stack(children: [
      Positioned.fill(
        child: IgnorePointer(ignoring: !_drawing, child: GestureDetector(
          onPanStart: (d) => setState(() => _strokes.add(_Stroke(_pen, 6)..points.add(d.localPosition))),
          onPanUpdate: (d) => setState(() => _strokes.last.points.add(d.localPosition)),
          child: CustomPaint(painter: _StrokePainter(_strokes)),
        )),
      ),
      for (final t in _texts.where((t) => t.iv == null)) layerBox(t),
    ]);

    Widget media;
    if (_isVideo) {
      media = video != null && video.value.isInitialized
          ? AspectRatio(
              aspectRatio: video.value.aspectRatio,
              child: Stack(fit: StackFit.expand, children: [
                GestureDetector(
                  onTap: () => video.value.isPlaying ? video.pause() : video.play(),
                  child: Stack(alignment: Alignment.center, children: [
                    Positioned.fill(child: VideoPlayer(video)),
                    AnimatedOpacity(
                      opacity: video.value.isPlaying ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, size: 52, color: Colors.black87),
                      ),
                    ),
                  ]),
                ),
                RepaintBoundary(key: _overlayKey, child: overlay),
                Positioned.fill(child: live),
              ]),
            )
          : const CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(Colors.white));
    } else {
      media = Stack(children: [
        RepaintBoundary(
          key: _canvasKey,
          child: Stack(children: [
            Image.file(_file, key: ValueKey(_file.path), fit: BoxFit.contain),
            Positioned.fill(child: overlay),
          ]),
        ),
        Positioned.fill(child: live),
      ]);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        // Leaving with edits asks "Save draft?" (status only).
        canPop: widget.chat != null || _posting || _leaving || !_hasContent,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_askLeave());
        },
        child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: true,
        body: Column(children: [
          SizedBox(height: top + 8),
          // ── Top bar ──
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              _EditorButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.maybePop(context)),
              // Scrolls sideways when the buttons do not fit.
              Expanded(child: Align(alignment: Alignment.centerRight, child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_strokes.isNotEmpty || _texts.isNotEmpty)
                  _EditorButton(
                    icon: Icons.undo_rounded,
                    tooltip: 'Undo',
                    onTap: () => setState(() {
                      if (_drawing && _strokes.isNotEmpty) {
                        _strokes.removeLast();
                      } else if (_texts.isNotEmpty) {
                        _texts.removeLast();
                      } else if (_strokes.isNotEmpty) {
                        _strokes.removeLast();
                      }
                    }),
                  ),
                if (_isVideo)
                  _EditorButton(
                    icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    tooltip: _muted ? 'Sound off' : 'Sound on',
                    active: _muted,
                    onTap: _toggleMute,
                  )
                else
                  _EditorButton(icon: Icons.crop_rotate_rounded, tooltip: 'Crop and rotate', active: _cropped, onTap: _crop),
                _EditorButton(icon: Icons.emoji_emotions_outlined, tooltip: 'Stickers', onTap: _addSticker),
                _EditorButton(icon: Icons.text_fields_rounded, tooltip: 'Add text', onTap: _addText),
                // Tagging people is for statuses, not media sent in a chat.
                if (widget.chat == null)
                  _EditorButton(icon: Icons.alternate_email_rounded, tooltip: 'Mention', active: _mentions.isNotEmpty, onTap: _mention),
                if (widget.chat == null && !_isVideo)
                  _EditorButton(icon: Icons.music_note_rounded, tooltip: 'Add audio from your phone', active: _cur.audio != null, onTap: _pickAudio),
                if (widget.chat == null)
                  _EditorButton(icon: Icons.schedule_rounded, tooltip: 'Post later', active: _publishAt != null, onTap: _schedule),
                if (widget.chat == null) _EditorButton(icon: Icons.bookmark_add_outlined, tooltip: 'Save draft', onTap: _saveDraftTap),
                _EditorButton(
                  icon: Icons.edit_outlined,
                  tooltip: _drawing ? 'Done drawing' : 'Draw',
                  active: _drawing,
                  onTap: () => setState(() => _drawing = !_drawing),
                ),
              ]),
              ))),
            ]),
          ),
          // Pen colours while drawing (also used for new text).
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: _drawing
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final c in _palette)
                        GestureDetector(
                          onTap: () => setState(() => _pen = c),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            width: c == _pen ? 30 : 24,
                            height: c == _pen ? 30 : 24,
                            decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                          ),
                        ),
                    ]),
                  )
                : const SizedBox(width: double.infinity),
          ),
          if (_cur.audio != null || _publishAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
                if (_cur.audio != null) StatusAudioChip(name: _cur.audio!.name, onRemove: () => setState(() => _cur.audio = null)),
                if (_publishAt != null)
                  GestureDetector(
                    onTap: _schedule,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.schedule_rounded, size: 15, color: Colors.white),
                        const SizedBox(width: 6),
                        Text('Posts ${scheduleLabel(_publishAt!)}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
              ]),
            ),
          if (_isVideo && video != null && video.value.isInitialized)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Column(children: [
                if (VideoEdit.supported)
                  _TrimStrip(
                    frames: _frames,
                    length: _videoLength,
                    start: _trimStart,
                    end: _end,
                    position: video.value.position,
                    maxSpan: _maxVideo,
                    onChanged: (start, end) {
                      setState(() {
                        _trimStart = start;
                        _trimEnd = end;
                      });
                      video.seekTo(start);
                    },
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: VideoProgressIndicator(video, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white24, backgroundColor: Colors.white12)),
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      () {
                        final span = _end - _trimStart;
                        final size = _sizeBytes == null || _videoLength == Duration.zero
                            ? null
                            : (_sizeBytes! * span.inMilliseconds / _videoLength.inMilliseconds).round();
                        return '${durationLabel(span)}${size == null ? '' : ' · ${_sizeLabel(size)}'}';
                      }(),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ]),
            ),
          Expanded(
            child: Listener(
              onPointerDown: _swipeDown,
              onPointerUp: _swipeUp,
              // Slide the new item in (one child only: the canvas keys and
              // the video player must never exist twice).
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_i),
                tween: Tween(begin: 1, end: 0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: 1 - t * 0.6,
                  child: FractionalTranslation(translation: Offset(_direction * 0.25 * t, 0), child: child),
                ),
                child: Center(child: media),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              _drawing
                  ? (_isVideo ? 'Draw on the video' : 'Draw on the photo')
                  : (_texts.isNotEmpty ? 'Drag, pinch or twist to adjust · hold to remove' : ''),
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          if (_items.length > 1)
            _ItemStrip(
              items: _items,
              selected: _i,
              canAdd: _items.length < _maxItems,
              onSelect: _select,
              onRemove: _removeCurrent,
              onAdd: _addMore,
            ),
          if (_posting) const LinearProgressIndicator(color: Colors.white, backgroundColor: Colors.white12),
          // ── Caption ──
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Container(
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(26), border: Border.all(color: Colors.white12)),
              // In a chat the send button sits inside, at the right end.
              padding: EdgeInsets.fromLTRB(14, 4, widget.chat != null ? 5 : 14, 4),
              child: Row(children: [
                // Gallery: add more photos/videos to post together.
                IconButton(
                  tooltip: 'Add more from gallery',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.add_photo_alternate_outlined, color: Colors.white, size: 24),
                  onPressed: _posting ? null : _addMore,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: _caption,
                    maxLength: 700,
                    minLines: 1,
                    maxLines: 4,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    cursorColor: Colors.white,
                    decoration: const InputDecoration(
                      hintText: 'Add a caption',
                      hintStyle: TextStyle(color: Colors.white54),
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                if (_canHd) ...[
                  const SizedBox(width: 6),
                  _hdButton(),
                ],
                if (_canViewOnce) ...[
                  const SizedBox(width: 6),
                  _viewOnceButton(),
                ],
                if (widget.chat != null) ...[
                  const SizedBox(width: 6),
                  _sendButton(36),
                ],
              ]),
            ),
          ),
          // ── Audience + send ──
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Row(children: [
                // Who it goes to on the left; send always at the far right.
                Expanded(child: Row(children: [
                if (widget.chat != null)
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(18)),
                      child: Text(widget.chat!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    ),
                  )
                else ...[
                Flexible(
                  child: _AudienceChip(
                    icon: Icons.motion_photos_on_outlined,
                    label: 'Status (${privacy == null ? 'My contacts' : statusPrivacyLabel(privacy)})',
                    selected: !_closeFriends,
                    onTap: () {
                      if (_closeFriends) {
                        setState(() => _closeFriends = false);
                      } else {
                        showStatusPrivacySheet(context);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                _AudienceChip(
                  icon: Icons.favorite_rounded,
                  iconColor: const Color(0xFFB084F5),
                  label: _closeFriends && friends > 0 ? 'Close friends ($friends)' : 'Close friends',
                  selected: _closeFriends,
                  onTap: _closeFriendsTap,
                  onLongPress: _editCloseFriends,
                ),
                ],
                ])),
                // Status: send here, at the end of the audience row. In a chat
                // it is at the end of the caption bar instead.
                if (widget.chat == null) ...[
                  const SizedBox(width: 10),
                  _sendButton(42),
                ],
              ]),
            ),
          ),
        ]),
      ),
      ),
    );
  }
}

/// Full-screen text entry for the "Aa" tool.
Future<String?> _textEditor(BuildContext context, {required String initial, required Color color}) {
  final c = TextEditingController(text: initial);
  return Navigator.of(context).push<String>(PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.black54,
    pageBuilder: (ctx, _, _) => Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.topRight,
            child: TextButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('Done', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
          Expanded(
            child: Center(
              child: TextField(
                controller: c,
                autofocus: true,
                maxLines: null,
                textAlign: TextAlign.center,
                cursorColor: color,
                style: TextStyle(color: color, fontSize: 32, fontWeight: FontWeight.w800),
                decoration: const InputDecoration(filled: false, border: InputBorder.none, hintText: 'Type text', hintStyle: TextStyle(color: Colors.white38)),
              ),
            ),
          ),
        ]),
      ),
    ),
  ));
}

/// Thumbnails of every item in the post: tap to edit one, × removes the
/// shown one, + adds more from the gallery. Edited items show a pencil.
class _ItemStrip extends StatefulWidget {
  const _ItemStrip({
    required this.items,
    required this.selected,
    required this.canAdd,
    required this.onSelect,
    required this.onRemove,
    required this.onAdd,
  });
  final List<_EditItem> items;
  final int selected;
  final bool canAdd;
  final ValueChanged<int> onSelect;
  final VoidCallback onRemove;
  final VoidCallback onAdd;

  @override
  State<_ItemStrip> createState() => _ItemStripState();
}

class _ItemStripState extends State<_ItemStrip> {
  static const _tile = 54.0;
  static const _gap = 6.0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(_ItemStrip old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected || old.items.length != widget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Keep the selected thumbnail on screen (centred when possible).
  void _reveal() {
    if (!_scroll.hasClients) return;
    final view = _scroll.position.viewportDimension;
    final target = 14 + widget.selected * (_tile + _gap) - (view - _tile) / 2;
    _scroll.animateTo(
      target.clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final selected = widget.selected;
    final canAdd = widget.canAdd;
    final onSelect = widget.onSelect;
    final onRemove = widget.onRemove;
    final onAdd = widget.onAdd;
    return SizedBox(
        height: 70,
        child: ListView.separated(
          controller: _scroll,
          physics: const BouncingScrollPhysics(),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
          itemCount: items.length + (canAdd ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (_, i) {
            if (i == items.length) {
              return GestureDetector(
                onTap: onAdd,
                child: Container(
                  width: _tile,
                  decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.add_rounded, color: Colors.white),
                ),
              );
            }
            final item = items[i];
            final on = i == selected;
            final preview = item.isVideo
                ? (item.thumb != null
                    ? Image.memory(item.thumb!, fit: BoxFit.cover)
                    : (item.frames.isNotEmpty ? Image.memory(item.frames.first, fit: BoxFit.cover) : const ColoredBox(color: Color(0xFF2C2C2E))))
                : Image.file(item.rendered ?? item.file, fit: BoxFit.cover, cacheWidth: 140, gaplessPlayback: true);
            return GestureDetector(
              onTap: () => onSelect(i),
              child: Container(
                width: _tile,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: on ? Colors.white : Colors.transparent, width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(fit: StackFit.expand, children: [
                  preview,
                  if (item.isVideo) const Positioned(left: 3, bottom: 3, child: Icon(Icons.videocam_rounded, color: Colors.white, size: 14)),
                  if (item.edited || item.caption.isNotEmpty)
                    const Positioned(right: 3, bottom: 3, child: Icon(Icons.edit_rounded, color: Colors.white, size: 12)),
                  if (on)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: GestureDetector(
                        onTap: onRemove,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 12),
                        ),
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

/// One overlay layer: big emoji sticker, "@Name" pill, or outlined text.
class _LayerText extends StatelessWidget {
  const _LayerText({required this.layer});
  final _TextLayer layer;

  @override
  Widget build(BuildContext context) {
    final iv = layer.iv;
    if (iv != null) return StatusStickerCard(sticker: iv);
    final gif = layer.gif;
    if (gif != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 180,
          child: AspectRatio(
            aspectRatio: gif.aspectRatio,
            child: CachedNetworkImage(imageUrl: gif.previewUrl, fit: BoxFit.cover, fadeInDuration: Duration.zero),
          ),
        ),
      );
    }
    final pic = layer.pic;
    // A still frame, so it can be burned into the picture.
    if (pic != null) return StickerView(sticker: pic, size: 150, animate: false);
    if (layer.sticker) return Text(layer.text, style: const TextStyle(fontSize: 72));
    if (layer.mentionUid != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Text(layer.text, style: const TextStyle(color: Color(0xFF1A7FE8), fontSize: 20, fontWeight: FontWeight.w800)),
      );
    }
    return Text(
      layer.text,
      style: TextStyle(color: layer.color, fontSize: 30, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 4, color: Colors.black54)]),
    );
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes);
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.length < 2) continue;
      final p = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (final q in s.points.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}

class _EditorButton extends StatelessWidget {
  const _EditorButton({required this.icon, required this.tooltip, required this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: active ? Colors.white : const Color(0xFF2C2C2E),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: 44, height: 44, child: Icon(icon, color: active ? Colors.black : Colors.white, size: 22)),
            ),
          ),
        ),
      );
}

class _AudienceChip extends StatelessWidget {
  const _AudienceChip({required this.icon, required this.label, required this.selected, required this.onTap, this.onLongPress, this.iconColor});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? const Color(0xFF48484A) : const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 17, color: iconColor ?? Colors.white),
              const SizedBox(width: 6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14))),
            ]),
          ),
        ),
      );
}


/// Trim strip: video frames with two handles; the span is capped at [maxSpan] (1:30 for status).
class _TrimStrip extends StatefulWidget {
  const _TrimStrip({
    required this.frames,
    required this.length,
    required this.start,
    required this.end,
    required this.position,
    required this.maxSpan,
    required this.onChanged,
  });

  final List<Uint8List> frames;
  final Duration length;
  final Duration start;
  final Duration end;
  final Duration position;
  final Duration maxSpan;
  final void Function(Duration start, Duration end) onChanged;

  @override
  State<_TrimStrip> createState() => _TrimStripState();
}

class _TrimStripState extends State<_TrimStrip> {
  static const _handle = 16.0;
  static const _minSpan = Duration(seconds: 1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth - _handle * 2;
        final total = widget.length.inMilliseconds.clamp(1, 1 << 31);
        double x(Duration d) => _handle + w * d.inMilliseconds / total;
        Duration at(double px) => Duration(milliseconds: (((px - _handle) / w) * total).round().clamp(0, total));

        final left = x(widget.start);
        final right = x(widget.end);
        void drag(bool isStart, double dx) {
          if (isStart) {
            var s = at(left + dx);
            if (widget.end - s < _minSpan) s = widget.end - _minSpan;
            if (widget.end - s > widget.maxSpan) s = widget.end - widget.maxSpan;
            widget.onChanged(s < Duration.zero ? Duration.zero : s, widget.end);
          } else {
            var e = at(right + dx);
            if (e - widget.start < _minSpan) e = widget.start + _minSpan;
            if (e - widget.start > widget.maxSpan) e = widget.start + widget.maxSpan;
            widget.onChanged(widget.start, e > widget.length ? widget.length : e);
          }
        }

        return SizedBox(
          height: 52,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              left: _handle,
              right: _handle,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: widget.frames.isEmpty
                    ? const ColoredBox(color: Color(0xFF2C2C2E))
                    : Row(children: [
                        for (final f in widget.frames) Expanded(child: Image.memory(f, fit: BoxFit.cover, height: 52, gaplessPlayback: true)),
                      ]),
              ),
            ),
            // Dim outside the selection.
            Positioned(left: _handle, top: 0, bottom: 0, width: (left - _handle).clamp(0, w), child: const ColoredBox(color: Color(0xAA000000))),
            Positioned(left: right, top: 0, bottom: 0, right: _handle, child: const ColoredBox(color: Color(0xAA000000))),
            // Selection frame.
            Positioned(
              left: left - _handle,
              width: right - left + _handle * 2,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.symmetric(horizontal: const BorderSide(color: Colors.white, width: 3)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            // Playhead.
            Positioned(left: x(widget.position) - 1, top: -3, bottom: -3, width: 2, child: const IgnorePointer(child: ColoredBox(color: Colors.white))),
            // Handles.
            for (final isStart in [true, false])
              Positioned(
                left: isStart ? left - _handle : right,
                top: 0,
                bottom: 0,
                width: _handle,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) => drag(isStart, d.delta.dx),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(isStart ? 6 : 0),
                        right: Radius.circular(isStart ? 0 : 6),
                      ),
                    ),
                    child: Icon(isStart ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, size: 16, color: Colors.black),
                  ),
                ),
              ),
          ]),
        );
      });
}

/// What the sticker tray returns: one of these is set.
typedef _TrayPick = ({String? emoji, Sticker? sticker, Gif? gif, StatusStickerKind? kind});

/// Emoji, my stickers, GIFs and live stickers (poll, question, link, place).
class _StickerTray extends StatelessWidget {
  const _StickerTray({required this.live});
  final bool live;

  @override
  Widget build(BuildContext context) {
    final tabs = ['Emoji', 'Stickers', 'GIFs', if (live) 'Poll and more'];
    _TrayPick pick({String? emoji, Sticker? sticker, Gif? gif, StatusStickerKind? kind}) =>
        (emoji: emoji, sticker: sticker, gif: gif, kind: kind);
    return DefaultTabController(
      length: tabs.length,
      child: SizedBox(
        height: 480,
        child: Column(children: [
          TabBar(tabs: [for (final t in tabs) Tab(text: t)]),
          Expanded(
            child: TabBarView(children: [
              ColoredBox(
                color: const Color(0xFF1C1C1E),
                child: EmojiPicker(
                  onEmojiSelected: (_, e) => Navigator.pop(context, pick(emoji: e.emoji)),
                  config: const Config(
                    emojiViewConfig: EmojiViewConfig(backgroundColor: Color(0xFF1C1C1E), emojiSizeMax: 34),
                    categoryViewConfig: CategoryViewConfig(backgroundColor: Color(0xFF1C1C1E), iconColorSelected: Colors.white, indicatorColor: Colors.white),
                    bottomActionBarConfig: BottomActionBarConfig(enabled: false),
                    searchViewConfig: SearchViewConfig(backgroundColor: Color(0xFF1C1C1E)),
                  ),
                ),
              ),
              StickerPanel(showPacks: false, onPick: (s) => Navigator.pop(context, pick(sticker: s))),
              GifPicker(onPick: (g) => Navigator.pop(context, pick(gif: g))),
              if (live)
                GridView.count(
                  crossAxisCount: 2,
                  padding: const EdgeInsets.all(16),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.7,
                  children: [
                    _LiveTile(icon: Icons.poll_rounded, label: 'Poll', colour: const Color(0xFF7C3AED), onTap: () => Navigator.pop(context, pick(kind: StatusStickerKind.poll))),
                    _LiveTile(icon: Icons.help_outline_rounded, label: 'Question', colour: const Color(0xFFDB2777), onTap: () => Navigator.pop(context, pick(kind: StatusStickerKind.question))),
                    _LiveTile(icon: Icons.link_rounded, label: 'Link', colour: const Color(0xFF1A7FE8), onTap: () => Navigator.pop(context, pick(kind: StatusStickerKind.link))),
                    _LiveTile(icon: Icons.location_on_rounded, label: 'Location', colour: const Color(0xFFE5484D), onTap: () => Navigator.pop(context, pick(kind: StatusStickerKind.location))),
                  ],
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _LiveTile extends StatelessWidget {
  const _LiveTile({required this.icon, required this.label, required this.colour, required this.onTap});
  final IconData icon;
  final String label;
  final Color colour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: colour.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: colour, size: 30),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(color: colour, fontWeight: FontWeight.w800, fontSize: 15)),
          ]),
        ),
      );
}
