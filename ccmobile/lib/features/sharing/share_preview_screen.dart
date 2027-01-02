import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:share_handler/share_handler.dart';

import '../../app/brand_config.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../core/routing/routes.dart';
import '../../core/widgets/dialogs.dart';
import '../chats/data/chat_repository.dart';
import '../chats/domain/chat_models.dart';
import '../chats/providers/chat_providers.dart';
import 'incoming_share.dart';

/// WhatsApp-style preview screen shown after selecting recipients.
/// Shows media preview with edit button and caption field.
class SharePreviewScreen extends ConsumerStatefulWidget {
  const SharePreviewScreen({
    super.key,
    required this.media,
    required this.selectedChatIds,
    required this.selectedNames,
  });

  final SharedMedia media;
  final List<String> selectedChatIds;
  final List<String> selectedNames;

  @override
  ConsumerState<SharePreviewScreen> createState() => _SharePreviewScreenState();
}

class _SharePreviewScreenState extends ConsumerState<SharePreviewScreen> {
  final _captionController = TextEditingController();
  final _captionFocus = FocusNode();
  bool _sending = false;
  SharedMedia? _editedMedia; // Track edited media

  @override
  void dispose() {
    _captionController.dispose();
    _captionFocus.dispose();
    super.dispose();
  }

  // Get current media (edited or original)
  SharedMedia get _currentMedia => _editedMedia ?? widget.media;
  List<SharedAttachment?> get _currentAttachments =>
      _currentMedia.attachments ?? const [];

  Future<void> _editMedia() async {
    final attachments = _currentAttachments;
    if (attachments.isEmpty) return;

    final firstAttachment = attachments.first;
    if (firstAttachment!.path.isEmpty) return;

    final filePath = firstAttachment.path;
    final file = File(filePath);
    if (!await file.exists()) return;

    // Check if it's an image
    final mime = lookupMimeType(filePath) ?? '';
    if (!mime.startsWith('image/')) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Not Supported'),
            content: const Text(
              'Only images can be edited. Video editing is not yet supported.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      return;
    }

    // Open image cropper
    try {
      final croppedFile = await ImageCropper().cropImage(
        sourcePath: filePath,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Edit Photo',
            toolbarColor: const Color(0xFF111B21),
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
            hideBottomControls: false,
          ),
          IOSUiSettings(title: 'Edit Photo', minimumAspectRatio: 0.1),
        ],
      );

      if (croppedFile != null && mounted) {
        // Update the media with edited file
        final newAttachment = SharedAttachment(
          path: croppedFile.path,
          type: firstAttachment.type,
        );

        setState(() {
          _editedMedia = SharedMedia(
            content: _currentMedia.content,
            attachments: [newAttachment, ...attachments.skip(1)],
          );
        });
      }
    } catch (e) {
      if (mounted) {
        showError(context, 'Failed to edit image: $e');
      }
    }
  }

  // ignore: unused_element -- available for future use in send button tooltip
  String _label() {
    final attachments = _currentAttachments;
    final text = _currentMedia.content?.trim() ?? '';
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

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);

    final uid = ref.read(currentUidProvider);
    if (uid == null) {
      setState(() => _sending = false);
      return;
    }

    final repo = ref.read(chatRepositoryProvider);
    final queue = ref.read(uploadQueueProvider.notifier);
    final caption = _captionController.text.trim();

    try {
      for (final chatId in widget.selectedChatIds) {
        // Send caption if provided, or original text content
        final textToSend = caption.isNotEmpty
            ? caption
            : (_currentMedia.content?.trim() ?? '');
        if (textToSend.isNotEmpty) {
          await repo.sendText(chatId, uid, textToSend);
        }

        // Send attachments (use edited media if available)
        final attachments = _currentAttachments;
        for (final a in attachments) {
          if (a == null) continue;
          final path = a.path;
          if (path.isEmpty) continue;
          final file = File(path);
          if (!await file.exists()) continue;
          final mime = lookupMimeType(path) ?? '';
          final aType = a.type;
          final type =
              aType == SharedAttachmentType.video ||
                  aType == SharedAttachmentType.audio ||
                  mime.startsWith('video/')
              ? MessageType.video
              : (aType == SharedAttachmentType.image ||
                    mime.startsWith('image/'))
              ? MessageType.image
              : MessageType.file;
          unawaited(
            queue.enqueue(
              chatId: chatId,
              file: file,
              type: type,
              fileName: path.split('/').last,
            ),
          );
        }
      }

      // Clear shared media and close both screens
      ref.read(incomingShareProvider.notifier).clear();
      if (mounted) {
        Navigator.of(context).pop(); // Close preview screen
        Navigator.of(context).pop(); // Close share sheet

        // If only one chat, navigate to it
        if (widget.selectedChatIds.length == 1) {
          context.push(Routes.chat(widget.selectedChatIds.first));
        }
      }
    } catch (e) {
      setState(() => _sending = false);
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final attachments = _currentAttachments;
    final hasMedia = attachments.isNotEmpty;

    final recipientText = widget.selectedNames.length == 1
        ? widget.selectedNames.first
        : '${widget.selectedNames.length} recipients';

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF0F141C) : const Color(0xFF111B21),
      appBar: AppBar(
        backgroundColor: dark
            ? const Color(0xFF0F141C)
            : const Color(0xFF111B21),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Send to',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => context.push(Routes.newGroup),
            child: Text(
              'New group',
              style: TextStyle(color: brand.primary, fontSize: 15),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Media preview
                  if (hasMedia)
                    _MediaPreview(
                      attachments: attachments,
                      onEdit: _editMedia, // Wire up real edit function
                    ),

                  const SizedBox(height: 16),

                  // Text content if no media
                  if (!hasMedia &&
                      _currentMedia.content != null &&
                      _currentMedia.content!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F2933),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _currentMedia.content!,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Bottom bar with caption and send button
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF1F2933) : const Color(0xFF1F2933),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              child: Row(
                children: [
                  // Media thumbnail with edit button
                  if (hasMedia && attachments.first?.path != null)
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 56,
                            height: 56,
                            color: Colors.black,
                            child: _buildThumbnail(attachments.first!),
                          ),
                        ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: GestureDetector(
                            onTap: _editMedia, // Wire up edit
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.edit,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                  const SizedBox(width: 12),

                  // Caption text field
                  Expanded(
                    child: TextField(
                      controller: _captionController,
                      focusNode: _captionFocus,
                      style: const TextStyle(color: Colors.white),
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: 'Add a message',
                        hintStyle: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF2A3942),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 8),

                  // Send button
                  Material(
                    color: brand.primary,
                    borderRadius: BorderRadius.circular(28),
                    child: InkWell(
                      onTap: _sending ? null : _send,
                      borderRadius: BorderRadius.circular(28),
                      child: Container(
                        width: 56,
                        height: 56,
                        alignment: Alignment.center,
                        child: _sending
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.send,
                                color: Colors.white,
                                size: 24,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Recipient name at very bottom
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            color: dark ? const Color(0xFF0F141C) : const Color(0xFF111B21),
            child: Text(
              recipientText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThumbnail(SharedAttachment attachment) {
    final path = attachment.path;
    if (path.isEmpty) {
      return const Icon(Icons.image, color: Colors.white54);
    }

    final file = File(path);
    if (!file.existsSync()) {
      return const Icon(Icons.broken_image, color: Colors.white54);
    }

    final isVideo =
        attachment.type == SharedAttachmentType.video ||
        attachment.type == SharedAttachmentType.audio;

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(file, fit: BoxFit.cover),
        if (isVideo)
          const Center(
            child: Icon(
              Icons.play_circle_filled,
              color: Colors.white,
              size: 24,
            ),
          ),
      ],
    );
  }
}

class _MediaPreview extends StatelessWidget {
  const _MediaPreview({required this.attachments, required this.onEdit});

  final List<SharedAttachment?> attachments;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(maxHeight: 400),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            // Main media
            if (attachments.first?.path != null)
              _buildMediaWidget(attachments.first!),

            // Edit button overlay
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: onEdit,
                icon: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.edit, color: Colors.white, size: 20),
                ),
              ),
            ),

            // Multiple items indicator
            if (attachments.length > 1)
              Positioned(
                bottom: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${attachments.length} items',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaWidget(SharedAttachment attachment) {
    final path = attachment.path;
    if (path.isEmpty) {
      return const Center(
        child: Icon(Icons.image, color: Colors.white54, size: 64),
      );
    }

    final file = File(path);
    if (!file.existsSync()) {
      return const Center(
        child: Icon(Icons.broken_image, color: Colors.white54, size: 64),
      );
    }

    final isVideo =
        attachment.type == SharedAttachmentType.video ||
        attachment.type == SharedAttachmentType.audio;

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(file, fit: BoxFit.contain),
        if (isVideo)
          const Center(
            child: Icon(
              Icons.play_circle_outline,
              color: Colors.white,
              size: 64,
            ),
          ),
      ],
    );
  }
}
