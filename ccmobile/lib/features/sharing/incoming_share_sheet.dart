import '../profile/data/profile_repository.dart';
import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:share_handler/share_handler.dart';

import '../../app/brand_config.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../core/routing/routes.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/avatar.dart';
import '../../core/media/video_edit.dart';
import '../chats/data/chat_repository.dart';
import '../chats/domain/chat_models.dart';
import '../chats/providers/chat_providers.dart';
import '../chats/widgets/chat_tile.dart';
import '../chats/screens/document_preview_screen.dart';
import '../status/screens/status_composer_screen.dart';
import 'incoming_share.dart';
import '../../core/widgets/app_sheet.dart';

/// Provider to hold media that should be sent after group creation
final pendingGroupShareProvider = StateProvider<SharedMedia?>((ref) => null);

/// Full-screen-style bottom sheet: the user picks who to send the shared
/// content to. Works for text, URLs, images, videos and files.
/// WhatsApp-style multi-select with max 5 recipients.
class IncomingShareSheet extends ConsumerStatefulWidget {
  const IncomingShareSheet({super.key, required this.media});
  final SharedMedia media;
  @override
  ConsumerState<IncomingShareSheet> createState() => _IncomingShareSheetState();
}

class _IncomingShareSheetState extends ConsumerState<IncomingShareSheet> {
  String _query = '';
  final Set<String> _selectedChatIds = {};
  bool _sending = false;
  static const int _maxSelections = 5;

  @override
  void initState() {
    super.initState();
    // Android Direct Share: if the user tapped a suggested contact in the
    // Sharesheet, the shortcut target is already set — auto-send without
    // making them tap again.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _autoSendIfShortcutTarget(),
    );
  }

  Future<void> _autoSendIfShortcutTarget() async {
    if (!mounted) return;
    final target = ref.read(shortcutTargetProvider);
    // iPhone: a person or group picked in the share sheet's people row comes
    // as the donated conversation (the chat id): straight to that chat.
    final picked = widget.media.conversationIdentifier;
    if (target == null && picked != null && picked.isNotEmpty) {
      final inbox = ref.read(inboxProvider).value ?? await ref.read(inboxProvider.future) ?? const <InboxEntry>[];
      if (!mounted || !inbox.any((e) => e.chatId == picked)) return;
      _selectedChatIds.add(picked);
      if (mounted) await _openPreview(context);
      return;
    }
    if (target == null) return;
    // Consume it so a subsequent share doesn't reuse the same target.
    ref.read(shortcutTargetProvider.notifier).clear();
    // Pre-select the conversation and go straight to send/preview.
    _selectedChatIds.add(target.chatId);
    if (mounted) await _openPreview(context);
  }

  // ignore: unused_element -- available for send button tooltip
  // ignore: unused_element -- available for send button tooltip
  String _label() {
    final attachments = widget.media.attachments ?? const <SharedAttachment?>[];
    final text = widget.media.content?.trim() ?? '';
    if (attachments.isEmpty && text.isNotEmpty) return 'message';
    if (attachments.length == 1) {
      final first = attachments.first;
      final type = first?.type;
      if (type == SharedAttachmentType.image) return 'photo';
      if (type == SharedAttachmentType.video ||
          type == SharedAttachmentType.audio) {
        return 'video';
      }
      return 'file';
    }
    if (attachments.isNotEmpty) return '${attachments.length} items';
    return 'content';
  }

  /// Donate an INSendMessageIntent (iOS) / update ranking signals (Android)
  /// after successfully sending to [chatId].
  void _donateAfterSend(String chatId, List<InboxEntry> inbox) {
    final entry = inbox.firstWhere(
      (e) => e.chatId == chatId,
      orElse: () => inbox.isNotEmpty
          ? inbox.first
          : const InboxEntry(chatId: '', type: ChatType.direct),
    );
    final uid = entry.otherUid ?? '';
    final t = chatTitle(ref, entry);
    unawaited(
      donateWithAvatar(
        recipientUid: uid,
        recipientName: t.title,
        conversationId: chatId,
        avatarUrl: t.photoPath,
        isGroup: entry.isGroup,
        phone: uid.isEmpty ? null : ref.read(userProfileProvider(uid)).value?.phoneNumber,
      ),
    );
  }

  Future<void> _openPreview(BuildContext context) async {
    if (_selectedChatIds.isEmpty) return;

    final attachments = [
      for (final a in widget.media.attachments ?? const <SharedAttachment?>[])
        if (a != null && a.path.isNotEmpty && File(a.path).existsSync()) a,
    ];
    if (attachments.isEmpty) {
      // Text only - send directly
      await _sendDirectly(context);
      return;
    }

    // Photos and videos go to the editor; documents (PDFs and other files)
    // to the document preview. Both are seen before anything is sent.
    bool isMedia(SharedAttachment a) {
      final mime = lookupMimeType(a.path) ?? '';
      return a.type == SharedAttachmentType.image ||
          a.type == SharedAttachmentType.video ||
          mime.startsWith('image/') ||
          mime.startsWith('video/');
    }

    bool isVideo(SharedAttachment a) =>
        a.type == SharedAttachmentType.video || (lookupMimeType(a.path) ?? '').startsWith('video/');
    final media = attachments.where(isMedia).toList();
    final documents = attachments.where((a) => !isMedia(a)).toList();

    final inbox = ref.read(inboxProvider).value ?? const [];
    final chatIds = _selectedChatIds.toList();
    final firstChatId = chatIds.first;
    final entry = inbox.firstWhere(
      (e) => e.chatId == firstChatId,
      orElse: () => InboxEntry(chatId: firstChatId, type: ChatType.direct),
    );
    final firstTitle = chatTitle(ref, entry).title;
    final recipient = chatIds.length == 1 ? firstTitle : '${chatIds.length} chats';

    // Taken before the sheet closes: its context is gone after that.
    final nav = Navigator.of(context, rootNavigator: true);
    final router = GoRouter.of(context);
    final queue = ref.read(uploadQueueProvider.notifier);
    Navigator.of(context).pop(); // close the share sheet

    var sent = false;
    if (media.isNotEmpty) {
      final result = await nav.push<bool>(
        MaterialPageRoute<bool>(
          fullscreenDialog: true,
          builder: (_) => StatusMediaComposer.many(
            chat: ChatMediaTarget(chatId: firstChatId, title: firstTitle),
            items: [for (final a in media) (file: File(a.path), isVideo: isVideo(a), length: null)],
          ),
        ),
      );
      sent = result == true;
    }
    if (documents.isNotEmpty && (media.isEmpty || sent)) {
      final caption = await nav.push<String>(
        MaterialPageRoute<String>(
          fullscreenDialog: true,
          builder: (_) => DocumentPreviewScreen(
            documents: [
              for (final d in documents) DocumentToSend(file: File(d.path), name: d.path.split(Platform.pathSeparator).last),
            ],
            recipient: recipient,
          ),
        ),
      );
      if (caption != null) {
        for (final chatId in chatIds) {
          for (var i = 0; i < documents.length; i++) {
            final path = documents[i].path;
            unawaited(
              queue.enqueue(
                chatId: chatId,
                file: File(path),
                type: MessageType.file,
                fileName: path.split(Platform.pathSeparator).last,
                // The caption goes with the first document.
                caption: i == 0 && caption.isNotEmpty ? caption : null,
              ),
            );
          }
          _donateAfterSend(chatId, inbox);
        }
        sent = true;
      }
    }

    ref.read(incomingShareProvider.notifier).clear();
    // Sent: open the chat it went to (not the chat list).
    if (sent) router.go(Routes.chat(firstChatId));
  }

  Future<void> _sendDirectly(BuildContext context) async {
    final text = widget.media.content?.trim() ?? '';
    if (text.isEmpty || _selectedChatIds.isEmpty) return;

    setState(() => _sending = true);

    try {
      final repo = ref.read(chatRepositoryProvider);
      final uid = ref.read(currentUidProvider)!;
      final inbox = ref.read(inboxProvider).value ?? const [];

      // Send to all selected chats
      for (final chatId in _selectedChatIds) {
        await repo.sendText(chatId, uid, text);
        // Donate the interaction so iOS surfaces this contact in the share sheet
        // faces row, and so the Android ranking service scores it higher.
        _donateAfterSend(chatId, inbox);
      }

      // Close the sheet, then open the chat it went to (not the chat list).
      if (context.mounted) {
        final router = GoRouter.of(context);
        final chatId = _selectedChatIds.first;
        Navigator.of(context).pop();
        router.go(Routes.chat(chatId));
      }

      // Clear incoming share
      ref.read(incomingShareProvider.notifier).clear();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to send: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final me = ref.watch(currentUidProvider) ?? '';
    final inbox = ref.watch(inboxProvider).value ?? const [];
    final q = _query.toLowerCase();

    // Filter: exclude archived, myself
    final filtered = inbox
        .where((e) => !e.removed && !e.archived && e.otherUid != me)
        .where((e) {
          if (q.isEmpty) return true;
          final t = chatTitle(ref, e);
          return t.title.toLowerCase().contains(q);
        })
        .toList();

    // Split into frequently contacted (recent activity) and others
    final now = DateTime.now();
    final frequently = filtered
        .where(
          (e) =>
              e.updatedAt != null &&
              e.updatedAt!.isAfter(now.subtract(const Duration(days: 7))),
        )
        .take(10)
        .toList();
    final recent = filtered.where((e) => !frequently.contains(e)).toList();

    final attachments = widget.media.attachments ?? const <SharedAttachment>[];
    final hasMedia = attachments.isNotEmpty;
    final sharedText = widget.media.content?.trim() ?? '';
    final hasUrl = UrlUtils.containsUrl(sharedText);
    final shouldShowPreview = hasMedia || hasUrl;
    final canSend = _selectedChatIds.isNotEmpty && !_sending;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.95,
        ),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF0F141C) : const Color(0xFF111B21),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top bar: Close button, Title, New group button
            Container(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 24,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  Text(
                    'Send to',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 18,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      // Store media for after group creation
                      ref.read(pendingGroupShareProvider.notifier).state =
                          widget.media;
                      // Clear the incoming share
                      ref.read(incomingShareProvider.notifier).clear();
                      // Close share sheet and navigate to group creation
                      Navigator.of(context).pop();
                      context.push(Routes.newGroup);
                    },
                    child: Text(
                      'New group',
                      style: TextStyle(color: brand.primary, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),

            // Search box
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search',
                  hintStyle: TextStyle(
                    color: Colors.white.withValues(alpha: 0.5),
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1F2933),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),

            // Scrollable content
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 20),
                children: [
                  // My status & New business broadcast
                  _SectionHeader(title: '', dark: dark),
                  _ContactTile(
                    leading: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: brand.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.radio_button_checked,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    title: 'My status',
                    subtitle: 'My contacts',
                    isSelected: false,
                    onTap: () async {
                      // Navigate to status composer with the shared media
                      if (!hasMedia) {
                        ref.read(incomingShareProvider.notifier).clear();
                        Navigator.of(context).pop();
                        context.push(Routes.statusComposer);
                        return;
                      }

                      final first = attachments.first;
                      if (first?.path == null || first!.path.isEmpty) return;
                      final file = File(first.path);
                      if (!file.existsSync()) return;

                      Navigator.of(context).pop();
                      await Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => StatusMediaComposer(
                            file: file,
                            isVideo: first.type == SharedAttachmentType.video,
                          ),
                        ),
                      );
                    },
                    dark: dark,
                  ),

                  // Business broadcast - only show for business flavor
                  if (brand.isBusiness)
                    _ContactTile(
                      leading: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: brand.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.campaign,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      title: 'New business broadcast',
                      subtitle: null,
                      isSelected: false,
                      onTap: () {
                        // TODO: Create broadcast
                        showDialog(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: const Text('Business Broadcast'),
                            content: const Text(
                              'Broadcast feature will be implemented in the next phase.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('OK'),
                              ),
                            ],
                          ),
                        );
                      },
                      dark: dark,
                    ),

                  // Frequently contacted
                  if (frequently.isNotEmpty) ...[
                    _SectionHeader(title: 'Frequently contacted', dark: dark),
                    ...frequently.map((e) => _buildContactTile(e, dark)),
                  ],

                  // Recent chats
                  if (recent.isNotEmpty) ...[
                    _SectionHeader(title: 'Recent chats', dark: dark),
                    ...recent.map((e) => _buildContactTile(e, dark)),
                  ],

                  if (filtered.isEmpty && q.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'No matches for "$_query"',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      // Bottom media preview bar - show when recipients selected and has media OR URL
      bottomSheet: (_selectedChatIds.isNotEmpty && shouldShowPreview)
          ? _BottomMediaPreview(
              media: widget.media,
              selectedCount: _selectedChatIds.length,
              canSend: canSend,
              onTap: canSend ? () => _openPreview(context) : null,
              brand: brand,
              dark: dark,
            )
          : null,
    );
  }

  Widget _buildContactTile(InboxEntry entry, bool dark) {
    final t = chatTitle(ref, entry);
    final isSelected = _selectedChatIds.contains(entry.chatId);
    final canSelect = _selectedChatIds.length < _maxSelections || isSelected;

    return _ContactTile(
      leading: Avatar(
        name: t.title,
        photoPath: t.photoPath,
        size: 48,
        isGroup: entry.isGroup,
      ),
      title: t.title,
      subtitle: entry.isGroup ? 'Group' : null,
      isSelected: isSelected,
      enabled: canSelect,
      onTap: () {
        if (!canSelect && !isSelected) return;
        setState(() {
          if (isSelected) {
            _selectedChatIds.remove(entry.chatId);
          } else {
            _selectedChatIds.add(entry.chatId);
          }
        });
      },
      dark: dark,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.dark});
  final String title;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    if (title.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.5),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.leading,
    required this.title,
    this.subtitle,
    required this.isSelected,
    required this.onTap,
    required this.dark,
    this.enabled = true,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  final bool dark;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: dark ? const Color(0xFF0F141C) : const Color(0xFF111B21),
      child: ListTile(
        enabled: enabled,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: leading,
        title: Text(
          title,
          style: TextStyle(
            color: enabled ? Colors.white : Colors.white.withValues(alpha: 0.3),
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 14,
                ),
              )
            : null,
        trailing: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: enabled
                  ? Colors.white.withValues(alpha: 0.3)
                  : Colors.white.withValues(alpha: 0.1),
              width: 2,
            ),
            color: isSelected ? theme.colorScheme.primary : Colors.transparent,
          ),
          child: isSelected
              ? const Icon(Icons.check, color: Colors.white, size: 16)
              : null,
        ),
        onTap: enabled ? onTap : null,
      ),
    );
  }
}

/// Bottom bar with media preview and send button (WhatsApp style)
class _BottomMediaPreview extends ConsumerStatefulWidget {
  const _BottomMediaPreview({
    required this.media,
    required this.selectedCount,
    required this.canSend,
    required this.onTap,
    required this.brand,
    required this.dark,
  });

  final SharedMedia media;
  final int selectedCount;
  final bool canSend;
  final VoidCallback? onTap;
  final BrandConfig brand;
  final bool dark;

  @override
  ConsumerState<_BottomMediaPreview> createState() =>
      _BottomMediaPreviewState();
}

class _BottomMediaPreviewState extends ConsumerState<_BottomMediaPreview> {
  Uint8List? _videoThumb;
  bool _loadingThumb = false;

  @override
  void initState() {
    super.initState();
    _loadVideoThumbnail();
  }

  Future<void> _loadVideoThumbnail() async {
    final attachments = widget.media.attachments ?? const <SharedAttachment>[];
    if (attachments.isEmpty) return;

    final first = attachments.first;
    if (first?.type != SharedAttachmentType.video) return;

    final aPath = first?.path;
    if (aPath == null || aPath.isEmpty) return;

    setState(() => _loadingThumb = true);

    try {
      final frames = await VideoEdit.thumbnails(aPath, count: 1, height: 160);
      if (frames.isNotEmpty && mounted) {
        setState(() {
          _videoThumb = frames.first;
          _loadingThumb = false;
        });
      }
    } catch (e) {
      print('[VideoThumb] Failed to generate thumbnail: $e');
      if (mounted) {
        setState(() => _loadingThumb = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final attachments = widget.media.attachments ?? const <SharedAttachment>[];
    final sharedText = widget.media.content?.trim() ?? '';
    final hasUrl = UrlUtils.containsUrl(sharedText);

    // Show preview for media OR text with URL
    if (attachments.isEmpty && !hasUrl) return const SizedBox.shrink();

    final first = attachments.isNotEmpty ? attachments.first : null;
    final isVideo = first?.type == SharedAttachmentType.video;
    final aPath = first?.path;
    final file = (aPath != null && aPath.isNotEmpty) ? File(aPath) : null;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1F2933),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.1), width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              // Media thumbnail or link icon
              GestureDetector(
                onTap: widget.onTap,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 50,
                    height: 50,
                    color: Colors.black26,
                    child: attachments.isNotEmpty
                        ? _buildThumbnail(file, isVideo, attachments.length)
                        : const Icon(
                            Icons.link,
                            color: Colors.white70,
                            size: 24,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Caption hint or shared text preview
              Expanded(
                child: GestureDetector(
                  onTap: widget.onTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2A3942),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      attachments.isEmpty && sharedText.isNotEmpty
                          ? sharedText
                          : 'Add a caption...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Send button
              GestureDetector(
                onTap: widget.onTap,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: widget.canSend
                        ? widget.brand.primary
                        : widget.brand.primary.withValues(alpha: 0.3),
                    shape: BoxShape.circle,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const Icon(Icons.send, color: Colors.white, size: 20),
                      if (widget.selectedCount > 0)
                        Positioned(
                          top: 2,
                          right: 2,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            child: Text(
                              '${widget.selectedCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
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
      ),
    );
  }

  Widget _buildThumbnail(File? file, bool isVideo, int totalCount) {
    if (file == null || !file.existsSync()) {
      return Icon(
        isVideo ? Ionicons.videocamOutline : Ionicons.imageOutline,
        color: Colors.white54,
        size: 24,
      );
    }

    Widget content;

    if (isVideo) {
      // Show video thumbnail from generated frames
      if (_videoThumb != null) {
        content = Image.memory(_videoThumb!, fit: BoxFit.cover);
      } else if (_loadingThumb) {
        content = const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white54,
            ),
          ),
        );
      } else {
        // Fallback: show icon if thumbnail generation failed
        content = Container(
          color: Colors.black54,
          child: const Icon(
            Ionicons.videocamOutline,
            color: Colors.white54,
            size: 24,
          ),
        );
      }
    } else {
      // Show image directly
      content = Image.file(file, fit: BoxFit.cover);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        // Video play icon overlay
        if (isVideo)
          const Center(
            child: Icon(
              Icons.play_circle_filled,
              color: Colors.white,
              size: 24,
            ),
          ),
        // Count badge if multiple items
        if (totalCount > 1)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$totalCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact preview of the shared content.
// ignore: unused_element -- available for inline preview without navigation
class _SharePreview extends StatelessWidget {
  const _SharePreview({required this.media});
  final SharedMedia media;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF1F2633) : const Color(0xFFF4F5F7);
    final text = media.content?.trim() ?? '';
    final attachments = media.attachments ?? const <SharedAttachment?>[];

    if (attachments.isEmpty && text.isNotEmpty) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.text_fields_rounded,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
    }

    if (attachments.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        itemCount: attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final a = attachments[i];
          if (a == null) return const SizedBox(width: 66, height: 66);
          final isMedia =
              a.type == SharedAttachmentType.image ||
              a.type == SharedAttachmentType.video;
          final aPath = a.path;
          final file = aPath.isNotEmpty ? File(aPath) : null;
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 66,
              height: 66,
              color: bg,
              child: isMedia && file != null && file.existsSync()
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(file, fit: BoxFit.cover),
                        if (a.type == SharedAttachmentType.video)
                          const Center(
                            child: Icon(
                              Icons.play_circle_filled_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                      ],
                    )
                  : Icon(
                      a.type == SharedAttachmentType.image
                          ? Ionicons.imageOutline
                          : a.type == SharedAttachmentType.video
                          ? Ionicons.videocamOutline
                          : Ionicons.documentOutline,
                      color: theme.colorScheme.onSurfaceVariant,
                      size: 28,
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Wraps the app root: watches [incomingShareProvider] and shows the
/// contact-picker sheet automatically whenever something is shared.
///
/// Uses the router's navigator key to access Navigator even when wrapped
/// around MaterialApp.
class IncomingShareListener extends ConsumerStatefulWidget {
  const IncomingShareListener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<IncomingShareListener> createState() =>
      _IncomingShareListenerState();
}

class _IncomingShareListenerState extends ConsumerState<IncomingShareListener> {
  bool _isShowingModal = false;

  @override
  Widget build(BuildContext context) {
    ref.listen<SharedMedia?>(incomingShareProvider, (previous, media) {
      print('[IncomingShareListener] ========================================');
      print('[IncomingShareListener] 🔔 State changed!');
      print(
        '[IncomingShareListener] Previous: ${previous != null ? "Had media" : "null"}',
      );
      print(
        '[IncomingShareListener] Current: ${media != null ? "Has media" : "null"}',
      );
      print('[IncomingShareListener] Time: ${DateTime.now()}');

      if (media == null || _isShowingModal) {
        print(
          '[IncomingShareListener] ⏭️  ${media == null ? "Media is null" : "Modal already showing"}, ignoring',
        );
        print(
          '[IncomingShareListener] ========================================',
        );
        return;
      }

      print(
        '[IncomingShareListener] ✅ Media received! Attempting to show modal...',
      );

      // Use post-frame callback to ensure we're not in the middle of a build
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showModalWithRetry(media);
      });
    });

    return widget.child;
  }

  void _showModalWithRetry(SharedMedia media, [int attempt = 0]) {
    const maxAttempts = 10;

    if (_isShowingModal || !mounted) {
      print('[IncomingShareListener] ❌ Already showing or not mounted');
      return;
    }

    print(
      '[IncomingShareListener] 🔍 Attempt ${attempt + 1}/$maxAttempts: Getting Navigator context...',
    );

    // Try to get navigator context from router's navigator key
    final router = ref.read(goRouterProvider);
    final navContext = router.routerDelegate.navigatorKey.currentContext;

    print(
      '[IncomingShareListener] Router navigator context: ${navContext != null ? "Found" : "null"}',
    );

    if (navContext != null && navContext.mounted) {
      final navigator = Navigator.maybeOf(navContext);
      print(
        '[IncomingShareListener] Navigator from router context: ${navigator != null ? "Available" : "null"}',
      );

      if (navigator != null) {
        print(
          '[IncomingShareListener] ========================================',
        );
        print('[IncomingShareListener] ✅ Navigator found! Showing modal...');
        print('[IncomingShareListener] 🚀 Calling showAppSheet...');
        print(
          '[IncomingShareListener] ========================================',
        );

        setState(() => _isShowingModal = true);

        showAppSheet<void>(
              context: navContext,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: Colors.transparent,
              builder: (_) {
                print(
                  '[IncomingShareListener] 🏗️  Building IncomingShareSheet widget',
                );
                return IncomingShareSheet(media: media);
              },
            )
            .then((_) {
              print('[IncomingShareListener] ✅ Modal dismissed by user');
              if (mounted) {
                setState(() => _isShowingModal = false);
              }
              // Clear the shared media from state
              ref.read(incomingShareProvider.notifier).clear();
            })
            .catchError((error, stackTrace) {
              print(
                '[IncomingShareListener] ========================================',
              );
              print(
                '[IncomingShareListener] ❌ ERROR showing modal bottom sheet!',
              );
              print('[IncomingShareListener] Error: $error');
              print('[IncomingShareListener] StackTrace: $stackTrace');
              print(
                '[IncomingShareListener] ========================================',
              );
              if (mounted) {
                setState(() => _isShowingModal = false);
              }
            });
        return;
      }
    }

    // Navigator not ready yet, retry if we haven't exceeded max attempts
    if (attempt < maxAttempts - 1) {
      print(
        '[IncomingShareListener] ⏳ Navigator not ready, waiting 500ms before retry...',
      );
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          _showModalWithRetry(media, attempt + 1);
        }
      });
    } else {
      print('[IncomingShareListener] ========================================');
      print(
        '[IncomingShareListener] ❌ TIMEOUT: Navigator never became available after $maxAttempts attempts',
      );
      print('[IncomingShareListener] Router: $router');
      print('[IncomingShareListener] RouterDelegate: ${router.routerDelegate}');
      print(
        '[IncomingShareListener] NavigatorKey: ${router.routerDelegate.navigatorKey}',
      );
      print('[IncomingShareListener] NavigatorKey.currentContext: $navContext');
      print('[IncomingShareListener] ========================================');
    }
  }
}
