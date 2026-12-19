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
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/bottom_sheet_menu.dart';
import '../../../core/widgets/dialogs.dart';
import '../../business/data/business_repository.dart';
import '../../media/screens/camera_screen.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../data/presence_service.dart';
import '../data/quick_replies.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../providers/voice_playback.dart';
import '../screens/location_picker_screen.dart';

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

final composerProvider = NotifierProvider.family<ComposerController, ComposerTarget, String>(ComposerController.new);

class Composer extends ConsumerStatefulWidget {
  const Composer({super.key, required this.chatId, required this.onSent, this.statusReply});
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

  /// The "+" grid open in place of the keyboard (WhatsApp).
  bool _attachOpen = false;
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
  double _smoothed = 0;
  Timer? _maxTimer;
  static const _maxVoice = Duration(minutes: 15);
  final List<double> _levels = [];
  StreamSubscription<Amplitude>? _ampSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _text.addListener(_onChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setTyping(false);
    _typingTimer?.cancel();
    _maxTimer?.cancel();
    // Explicitly stop before disposing so iOS releases the microphone even
    // when the user leaves the chat during a recording.
    unawaited(_disposeRecorder());
    _live.dispose();
    _slide.dispose();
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
      unawaited(_stopRecording(send: false));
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
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    await _recorder.dispose().catchError((_) {});
  }

  void _onChanged() {
    setState(() {});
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
    ref.read(presenceServiceProvider).setTyping(widget.chatId, uid, value).catchError((_) {});
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final uid = ref.read(currentUidProvider)!;
    final target = ref.read(composerProvider(widget.chatId));
    final repo = ref.read(chatRepositoryProvider);
    _text.clear();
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
          unawaited(repo.sendStatusReply(widget.chatId, uid, text, widget.statusReply!).catchError((Object e) {
            if (mounted) showError(context, e);
          }));
        } else {
          // Regular message or reply to another message
          unawaited(repo.sendText(widget.chatId, uid, text, replyTo: target.replyTo).catchError((Object e) {
            if (mounted) showError(context, e);
          }));
        }
        widget.onSent();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ── Attachments ──
  List<SheetTile<String>> _attachTiles() {
    final brand = ref.read(brandProvider);
    const grey = Color(0xFFE5E5EA);
    const yellow = Color(0xFFFACC15);
    const teal = Color(0xFF2DD4BF);
    const orange = Color(0xFFF59E0B);
    return [
            SheetTile(value: 'camera', icon: Ionicons.camera, label: 'Camera', colour: grey),
            SheetTile(value: 'gallery', icon: Ionicons.images, label: 'Photos', colour: AppColors.blue),
            SheetTile(value: 'file', icon: Ionicons.document, label: 'Document', colour: AppColors.blue),
            SheetTile(value: 'location', icon: Ionicons.location, label: 'Location', colour: AppColors.success),
            // Picks from the phone book, which browsers do not have.
            if (!kIsWeb) SheetTile(value: 'contact', icon: Ionicons.person, label: 'Contact', colour: grey),
            if (brand.features.catalog)
              SheetTile(value: 'catalog', icon: Ionicons.storefront, label: 'Catalog', colour: grey),
            if (brand.isBusiness) SheetTile(value: 'quick', icon: Ionicons.flash, label: 'Quick replies', colour: yellow),
            SheetTile(value: 'poll', icon: Ionicons.statsChart, label: 'Poll', colour: orange),
            if (brand.isBusiness) SheetTile(value: 'event', icon: Ionicons.calendar, label: 'Event', colour: AppColors.danger),
            if (brand.isBusiness) SheetTile(value: 'payment', icon: Ionicons.cash, label: 'Payment request', colour: teal),
    ];
  }

  /// "+": open/close the inline grid. [direct] runs one action straight away.
  Future<void> _attach({String? direct}) async {
    if (direct == null) {
      setState(() {
        _attachOpen = !_attachOpen;
        _emoji = false;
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
              .push<CameraResult>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const CameraCaptureScreen()));
          if (got != null) {
            // Several items when picked from the camera's gallery.
            for (final (i, m) in [(file: got.file, isVideo: got.isVideo), ...got.more].indexed) {
              unawaited(queue.enqueue(
                chatId: widget.chatId,
                file: m.file,
                type: m.isVideo ? MessageType.video : MessageType.image,
                replyTo: i == 0 ? reply : null,
                statusReply: i == 0 ? statusReply : null,
              ));
            }
          }
        case 'gallery':
          final picked = await ImagePicker().pickMultipleMedia(limit: 10);
          for (final x in picked) {
            final isVideo = (lookupMimeType(x.path) ?? '').startsWith('video/');
            unawaited(queue.enqueue(
              chatId: widget.chatId, 
              file: File(x.path), 
              type: isVideo ? MessageType.video : MessageType.image, 
              replyTo: reply,
              statusReply: statusReply,
            ));
          }
        case 'video':
          final x = await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 3));
          if (x != null) unawaited(queue.enqueue(
            chatId: widget.chatId, 
            file: File(x.path), 
            type: MessageType.video, 
            replyTo: reply,
            statusReply: statusReply,
          ));
        case 'file':
          final files = await FilePicker.pickFiles();
          final f = files.isEmpty ? null : files.first;
          if (f?.path != null) {
            unawaited(queue.enqueue(
              chatId: widget.chatId, 
              file: File(f!.path!), 
              type: MessageType.file, 
              fileName: f.name, 
              replyTo: reply,
              statusReply: statusReply,
            ));
          }
        case 'location':
          final place = await Navigator.of(context, rootNavigator: true)
              .push<PickedPlace>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LocationPickerScreen()));
          if (place != null) {
            await ref.read(chatRepositoryProvider).sendLocation(
                  widget.chatId,
                  ref.read(currentUidProvider)!,
                  name: place.name,
                  lat: place.lat,
                  lng: place.lng,
                );
          }
        case 'contact':
          await _shareContact();
        case 'poll':
          await _createPoll();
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
        SheetAction(const QuickReply(id: '', title: '', text: ''), 'New quick reply', icon: Ionicons.add),
      ],
    );
    if (action == null || !mounted) return;
    if (action.id.isEmpty) {
      await _addQuickReply();
      return;
    }
    final uid = ref.read(currentUidProvider)!;
    await ref.read(chatRepositoryProvider).sendText(widget.chatId, uid, action.text);
  }

  Future<void> _addQuickReply() async {
    final title = await promptText(context, title: 'Quick reply name', hint: 'e.g. Greeting', maxLength: 40);
    if (title == null || title.isEmpty || !mounted) return;
    final text = await promptText(context, title: 'Quick reply message', hint: 'What gets sent', maxLength: 1000);
    if (text == null || text.isEmpty || !mounted) return;
    await ref.read(quickRepliesProvider.notifier).add(title, text);
    if (mounted) showSnack(context, 'Quick reply saved');
  }

  /// Business event: schedule a meeting with this chat's other members.
  Future<void> _createEvent() async {
    final title = await promptText(context, title: 'Event title', hint: 'e.g. Site visit', maxLength: 200);
    if (title == null || title.isEmpty || !mounted) return;
    final start = await pickDateTime(context, initial: DateTime.now().add(const Duration(hours: 1)));
    if (start == null || !mounted) return;
    final uid = ref.read(currentUidProvider)!;
    final chat = await ref.read(chatRepositoryProvider).getChat(widget.chatId);
    if (!mounted) return;
    final others = (chat?.members ?? const []).where((m) => m != uid).toList();
    if (others.isEmpty) {
      showSnack(context, 'There is no one else to invite in this chat.', error: true);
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
    final amount = await promptText(context, title: 'Payment request amount', hint: 'e.g. R250', maxLength: 40);
    if (amount == null || amount.isEmpty || !mounted) return;
    final note = await promptText(context, title: 'Note (optional)', maxLength: 300);
    if (!mounted) return;
    await ref.read(chatRepositoryProvider).sendPaymentRequest(
          widget.chatId,
          ref.read(currentUidProvider)!,
          amount: amount,
          note: note,
        );
  }

  /// In-app camera: photo or video comes back and goes straight to the queue.
  Future<void> _openCamera() async {
    final got = await Navigator.of(context, rootNavigator: true).push<CameraResult>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const CameraCaptureScreen()),
    );
    if (got == null || !mounted) return;
    final queue = ref.read(uploadQueueProvider.notifier);
    for (final m in [(file: got.file, isVideo: got.isVideo), ...got.more]) {
      unawaited(queue.enqueue(
        chatId: widget.chatId,
        file: m.file,
        type: m.isVideo ? MessageType.video : MessageType.image,
      ));
    }
    widget.onSent();
  }

  Future<void> _shareContact() async {
    final contact = await FlutterContacts.native.showPicker(properties: {ContactProperty.name, ContactProperty.phone});
    if (contact == null || contact.phones.isEmpty) return;
    final phone = toE164(contact.phones.first.number) ?? contact.phones.first.number;
    final uid = ref.read(currentUidProvider)!;
    await ref.read(chatRepositoryProvider).sendContact(widget.chatId, uid, name: contact.displayName ?? phone, phone: phone);
  }

  Future<void> _createPoll() async {
    final result = await showModalBottomSheet<({String question, List<String> options, bool multiple})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PollSheet(),
    );
    if (result == null) return;
    final uid = ref.read(currentUidProvider)!;
    await ref.read(chatRepositoryProvider).sendPoll(widget.chatId, uid, question: result.question, options: result.options, multiple: result.multiple);
  }

  Future<void> _shareCatalogItem() async {
    final uid = ref.read(currentUidProvider)!;
    final item = await showModalBottomSheet<CatalogItem>(
      context: context,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final items = ref.watch(catalogProvider(uid)).value ?? const [];
        if (items.isEmpty) {
          return const SafeArea(child: Padding(padding: EdgeInsets.all(Gap.xl), child: Text('Your catalog is empty. Add products in Business > Catalog.')));
        }
        return SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final i in items)
              ListTile(
                leading: i.imagePath == null
                    ? const CircleAvatar(child: Icon(Ionicons.bagHandleOutline))
                    : StorageImage(i.imagePath!, width: 48, height: 48, borderRadius: BorderRadius.circular(8)),
                title: Text(i.name),
                subtitle: Text(i.price),
                onTap: () => Navigator.pop(ctx, i),
              ),
          ]),
        );
      }),
    );
    if (item == null) return;
    await ref.read(chatRepositoryProvider).sendCatalogItem(widget.chatId, uid, item.toMessage(uid));
  }

  // ── Voice notes ──
  /// Start recording. [locked]: hands-free (tap to start), else hold.
  Future<void> _startRecording({bool locked = false}) async {
    if (_recording) return;
    if (!await _recorder.hasPermission()) {
      if (mounted) showSnack(context, 'Allow microphone access in Settings to record voice messages.', error: true);
      return;
    }
    // Don't record over a voice note that is playing.
    await ref.read(voicePlaybackProvider.notifier).pause();
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    // Voice-grade AAC: ~4 KB/s, so notes upload fast on mobile data.
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 32000,
        sampleRate: 22050,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: path,
    );
    HapticFeedback.mediumImpact();
    _levels.clear();
    _smoothed = 0;
    _live.value = const [];
    _slide.value = 0;
    _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 50)).listen((a) {
      // Speech sits around -45..-5 dBFS; spread that over the bar height.
      final v = ((a.current + 45) / 40).clamp(0.04, 1.0);
      _levels.add(v);
      // Fast attack, smooth release, so the bars move with the voice.
      _smoothed = v > _smoothed ? v : _smoothed * 0.72 + v * 0.28;
      final next = [..._live.value, _smoothed];
      _live.value = next.length > 90 ? next.sublist(next.length - 90) : next;
    });
    _recordStart = DateTime.now();
    _maxTimer = Timer(_maxVoice, () => _stopRecording(send: true));
    setState(() {
      _recording = true;
      _locked = locked;
      _emoji = false;
      _attachOpen = false;
    });
  }

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    _maxTimer?.cancel();
    await _ampSub?.cancel();
    final path = await _recorder.stop();
    final elapsed = DateTime.now().difference(_recordStart ?? DateTime.now());
    if (!mounted) return;
    setState(() {
      _recording = false;
      _locked = false;
    });
    _slide.value = 0;
    if (!send || path == null) {
      HapticFeedback.heavyImpact();
      if (path != null) File(path).delete().ignore();
      return;
    }
    if (elapsed < const Duration(milliseconds: 800)) {
      showSnack(context, 'Hold on a little longer to record a voice message.');
      File(path).delete().ignore();
      return;
    }
    HapticFeedback.lightImpact();
    unawaited(ref.read(uploadQueueProvider.notifier).enqueue(
          chatId: widget.chatId,
          file: File(path),
          type: MessageType.voice,
          durationMs: elapsed.inMilliseconds,
          waveform: _downsample(_levels, 40),
          replyTo: ref.read(composerProvider(widget.chatId)).replyTo,
        ));
    ref.read(composerProvider(widget.chatId).notifier).clear();
    widget.onSent();
  }

  /// Finger moved while holding the mic: left cancels, up locks.
  void _onHoldMove(LongPressMoveUpdateDetails d) {
    if (!_recording || _locked) return;
    final o = d.offsetFromOrigin;
    _slide.value = o.dx.clamp(-200.0, 0.0);
    if (o.dx < -120) {
      _stopRecording(send: false);
    } else if (o.dy < -80) {
      HapticFeedback.selectionClick();
      setState(() => _locked = true);
      _slide.value = 0;
    }
  }

  /// Peak per bucket: the stored waveform keeps the loud syllables.
  static List<double> _downsample(List<double> values, int n) {
    double r(double v) => (v * 100).roundToDouble() / 100;
    if (values.length <= n) return values.map(r).toList();
    final step = values.length / n;
    return [
      for (var i = 0; i < n; i++)
        r(values.sublist((i * step).floor(), math.min(values.length, ((i + 1) * step).ceil())).reduce(math.max)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = ref.watch(composerProvider(widget.chatId));
    final brand = ref.watch(brandProvider);
    final hasText = _text.text.trim().isNotEmpty;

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
      color: theme.brightness == Brightness.dark ? theme.colorScheme.surface : const Color(0xFFF6F6F6),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (target.replyTo != null || target.editing != null) _TargetBanner(target: target, onClose: () {
            if (target.editing != null) _text.clear();
            ref.read(composerProvider(widget.chatId).notifier).clear();
          }),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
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
                        tooltip: _attachOpen ? 'Keyboard' : 'Attach',
                        icon: Icon(_attachOpen ? Ionicons.keypadOutline : Ionicons.add, size: 28),
                        onPressed: _attach,
                      ),
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        decoration: BoxDecoration(
                          color: theme.brightness == Brightness.dark ? const Color(0xFF1F2633) : Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6), width: 0.6),
                        ),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          const SizedBox(width: 14),
                          Expanded(
                            child: TextField(
                              controller: _text,
                              focusNode: _focus,
                              minLines: 1,
                              maxLines: 6,
                              textCapitalization: TextCapitalization.sentences,
                              keyboardType: TextInputType.multiline,
                              onTap: () => setState(() {
                                _emoji = false;
                                _attachOpen = false;
                              }),
                              style: const TextStyle(fontSize: 16.5),
                              decoration: InputDecoration(
                                hintText: target.editing != null ? 'Edit message' : '',
                                filled: false,
                                isDense: true,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: _emoji ? 'Keyboard' : 'Emoji',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(_emoji ? Ionicons.keypadOutline : Ionicons.documentTextOutline),
                            onPressed: () {
                              setState(() {
                                _emoji = !_emoji;
                                _attachOpen = false;
                              });
                              if (_emoji) {
                                _focus.unfocus();
                              } else {
                                _focus.requestFocus();
                              }
                            },
                          ),
                        ]),
                      ),
                    ),
                    if (!hasText && target.editing == null)
                      IconButton(
                        tooltip: 'Camera',
                        icon: const Icon(Ionicons.cameraOutline, size: 26),
                        onPressed: _openCamera,
                      ),
                    ],
                    Padding(
                      key: const ValueKey('composer-action'),
                      padding: const EdgeInsets.only(left: 2, right: 2),
                      child: _recording && _locked
                          ? _RoundButton(icon: Ionicons.send, tooltip: 'Send voice message', onTap: () => _stopRecording(send: true), colour: brand.primary, size: 44)
                          : hasText || target.editing != null
                          ? _RoundButton(icon: target.editing != null ? Ionicons.checkmark : Ionicons.send, tooltip: 'Send', onTap: _send, colour: brand.primary)
                          : GestureDetector(
                              // Hold to record and release to send; slide left
                              // to cancel, up to lock. A tap records hands-free.
                              onLongPressStart: (_) => _startRecording(),
                              onLongPressMoveUpdate: _onHoldMove,
                              onLongPressEnd: (_) {
                                if (_recording && !_locked) _stopRecording(send: true);
                              },
                              onTap: () => _recording ? _stopRecording(send: true) : _startRecording(locked: true),
                              child: AnimatedScale(
                                scale: _recording ? 1.25 : 1,
                                duration: const Duration(milliseconds: 160),
                                child: _RoundButton(
                                  icon: Ionicons.mic,
                                  tooltip: 'Hold to record a voice message',
                                  onTap: null,
                                  colour: _recording
                                      ? AppColors.danger
                                      : (theme.brightness == Brightness.dark ? Colors.white : brand.primary),
                                  iconColour: _recording || theme.brightness != Brightness.dark ? Colors.white : Colors.black,
                                  size: 40,
                                ),
                              ),
                            ),
                    ),
                  ]),
          ),
          if (_emoji)
            SizedBox(
              height: 280,
              child: EmojiPicker(textEditingController: _text),
            ),
          if (_attachOpen && !_recording)
            _AttachGrid(tiles: _attachTiles(), onPick: (v) => _attach(direct: v)),
        ]),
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

class _RecordingPanelState extends State<_RecordingPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  late final Timer _clock = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));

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
      child: Row(children: [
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
          child: const Icon(Ionicons.ellipse, color: AppColors.danger, size: 12),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 48,
          child: Text(
            durationLabel(elapsed),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
        Expanded(
          child: widget.locked
              ? RepaintBoundary(
                  child: CustomPaint(painter: _LiveBars(widget.levels, widget.accent), size: const Size(double.infinity, 36)),
                )
              : ValueListenableBuilder<double>(
                  valueListenable: widget.slide,
                  builder: (_, dx, _) => Transform.translate(
                    offset: Offset(dx * 0.6, 0),
                    child: Opacity(
                      opacity: (1 + dx / 140).clamp(0.2, 1.0),
                      child: Row(children: [
                        Expanded(
                          child: RepaintBoundary(
                            child: CustomPaint(painter: _LiveBars(widget.levels, widget.accent), size: const Size(double.infinity, 36)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Ionicons.chevronBack, size: 14, color: scheme.onSurfaceVariant),
                        Text('Slide to cancel', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                        const SizedBox(width: 6),
                        Icon(Ionicons.lockClosedOutline, size: 14, color: scheme.onSurfaceVariant),
                      ]),
                    ),
                  ),
                ),
        ),
        const SizedBox(width: 8),
      ]),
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
    final shown = values.length > count ? values.sublist(values.length - count) : values;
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
      child: LayoutBuilder(builder: (_, box) {
        // Four across on phones, more on wide windows.
        final cols = (box.maxWidth / 96).floor().clamp(4, 8);
        final w = box.maxWidth / cols;
        return Wrap(runSpacing: 18, children: [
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
                  child: Column(children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(t.icon, color: dark || t.colour != const Color(0xFFE5E5EA) ? t.colour : Colors.black54, size: 30),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface),
                    ),
                  ]),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap, required this.colour, required this.tooltip, this.iconColour = Colors.white, this.size = 48});
  final IconData icon;
  final VoidCallback? onTap;
  final Color colour;
  final String tooltip;
  final Color iconColour;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: colour,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, color: iconColour, size: size * 0.5)),
          ),
        ),
      );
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
    final who = target.editing != null ? 'Editing message' : (m.senderId == me ? 'Replying to yourself' : 'Replying to ${ref.watch(displayNameProvider(m.senderId))}');
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.sm, Gap.sm, Gap.sm, 0),
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, 0, Gap.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border(left: BorderSide(color: theme.colorScheme.primary, width: 3)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(who, style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w700, fontSize: 13)),
            Text(m.text ?? m.type.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
          ]),
        ),
        IconButton(tooltip: 'Cancel', icon: const Icon(Ionicons.close), onPressed: onClose),
      ]),
    );
  }
}

class _PollSheet extends StatefulWidget {
  const _PollSheet();
  @override
  State<_PollSheet> createState() => _PollSheetState();
}

class _PollSheetState extends State<_PollSheet> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  bool _multiple = false;

  @override
  void dispose() {
    _question.dispose();
    for (final c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filled = _options.where((c) => c.text.trim().isNotEmpty).length;
    final valid = _question.text.trim().isNotEmpty && filled >= 2;
    return Padding(
      padding: EdgeInsets.only(left: Gap.lg, right: Gap.lg, bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.lg),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Create poll', style: Theme.of(context).textTheme.titleLarge),
          Gap.h16,
          TextField(controller: _question, maxLength: 300, decoration: const InputDecoration(labelText: 'Question'), onChanged: (_) => setState(() {})),
          for (var i = 0; i < _options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.sm),
              child: TextField(
                controller: _options[i],
                maxLength: 100,
                decoration: InputDecoration(labelText: 'Option ${i + 1}', counterText: ''),
                onChanged: (_) => setState(() {
                  if (i == _options.length - 1 && _options[i].text.isNotEmpty && _options.length < 12) _options.add(TextEditingController());
                }),
              ),
            ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow multiple answers'),
            value: _multiple,
            onChanged: (v) => setState(() => _multiple = v),
          ),
          Gap.h8,
          FilledButton(
            onPressed: valid
                ? () => Navigator.pop(context, (
                      question: _question.text.trim(),
                      options: _options.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList(),
                      multiple: _multiple,
                    ))
                : null,
            child: const Text('Send poll'),
          ),
        ]),
      ),
    );
  }
}
