import 'dart:async' show unawaited;
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:share_handler/share_handler.dart';
import '../../app/brand_config.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../core/routing/routes.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/highlight_text.dart';
import '../chats/data/chat_repository.dart';
import '../chats/domain/chat_models.dart';
import '../chats/providers/chat_providers.dart';
import '../chats/widgets/chat_tile.dart';
import 'incoming_share.dart';

/// Full-screen-style bottom sheet: the user picks who to send the shared
/// content to. Works for text, URLs, images, videos and files.
class IncomingShareSheet extends ConsumerStatefulWidget {
  const IncomingShareSheet({super.key, required this.media});
  final SharedMedia media;
  @override
  ConsumerState<IncomingShareSheet> createState() => _IncomingShareSheetState();
}

class _IncomingShareSheetState extends ConsumerState<IncomingShareSheet> {
  String _query = '';
  bool _sending = false;

  String _label() {
    final attachments = widget.media.attachments ?? const <SharedAttachment>[];
    final text = widget.media.content?.trim() ?? '';
    if (attachments.isEmpty && text.isNotEmpty) return 'Share message';
    if (attachments.length == 1) {
      final first = attachments.first;
      final type = first?.type;
      if (type == SharedAttachmentType.image) return 'Share photo';
      if (type == SharedAttachmentType.video || type == SharedAttachmentType.audio) return 'Share video';
      return 'Share file';
    }
    if (attachments.isNotEmpty) return 'Share ${attachments.length} items';
    return 'Share';
  }

  Future<void> _sendTo(BuildContext context, InboxEntry entry) async {
    if (_sending) return;
    setState(() => _sending = true);
    final uid = ref.read(currentUidProvider);
    if (uid == null) { setState(() => _sending = false); return; }
    final repo = ref.read(chatRepositoryProvider);
    final queue = ref.read(uploadQueueProvider.notifier);
    final chatId = entry.chatId;
    try {
      // Text / URL content
      final text = widget.media.content?.trim() ?? '';
      if (text.isNotEmpty) {
        await repo.sendText(chatId, uid, text);
      }
      // Attachments
      final attachments = widget.media.attachments ?? const <SharedAttachment>[];
      for (final a in attachments) {
        if (a == null) continue;
        final path = a.path;
        if (path == null || path.isEmpty) continue;
        final file = File(path);
        if (!await file.exists()) continue;
        final mime = lookupMimeType(path) ?? '';
        final aType = a.type;
        final type = aType == SharedAttachmentType.video ||
                     aType == SharedAttachmentType.audio ||
                     mime.startsWith('video/')
            ? MessageType.video
            : (aType == SharedAttachmentType.image || mime.startsWith('image/'))
                ? MessageType.image
                : MessageType.file;
        unawaited(queue.enqueue(
          chatId: chatId,
          file: file,
          type: type,
          fileName: path.split('/').last,
        ));
      }
      ref.read(incomingShareProvider.notifier).clear();
      if (context.mounted) {
        Navigator.of(context).pop();
        context.push(Routes.chat(chatId));
      }
    } catch (e) {
      setState(() => _sending = false);
      if (context.mounted) showError(context, e);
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
    // Most-recent first, exclude myself and archived
    final filtered = inbox
        .where((e) => !e.removed && !e.archived && e.otherUid != me)
        .where((e) {
          if (q.isEmpty) return true;
          final t = chatTitle(ref, e);
          return t.title.toLowerCase().contains(q) ||
              (e.lastMessage?.text.toLowerCase().contains(q) ?? false);
        })
        .toList();

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141C) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Handle bar
        Center(
          child: Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            width: 38, height: 4,
            decoration: BoxDecoration(color: theme.dividerColor, borderRadius: BorderRadius.circular(2)),
          ),
        ),
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [brand.primary, Color.lerp(brand.primary, brand.accent, 0.85)!]),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.share_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_label(), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text('Select who to send to', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ])),
            if (_sending) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          ]),
        ),
        // Content preview
        _SharePreview(media: widget.media),
        // Search box
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search chats and contacts',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        // Chat list
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(q.isEmpty ? 'No recent chats' : 'No matches for "$_query"',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
          )
        else
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final e = filtered[i];
                final t = chatTitle(ref, e);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  leading: Avatar(name: t.title, photoPath: t.photoPath, size: 50, isGroup: e.isGroup),
                  title: HighlightText(t.title, query: _query,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  subtitle: e.lastMessage != null
                      ? Text(e.lastMessage!.text, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant))
                      : null,
                  trailing: Text(chatListStamp(e.updatedAt),
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12)),
                  onTap: () => _sendTo(context, e),
                );
              },
            ),
          ),
      ]),
    );
  }
}

/// Compact preview of the shared content.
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
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Icons.text_fields_rounded, size: 20, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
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
          final isMedia = a.type == SharedAttachmentType.image || a.type == SharedAttachmentType.video;
          final aPath = a.path;
          final file = (aPath != null && aPath.isNotEmpty) ? File(aPath) : null;
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 66, height: 66,
              color: bg,
              child: isMedia && file != null && file.existsSync()
                  ? Stack(fit: StackFit.expand, children: [
                      Image.file(file, fit: BoxFit.cover),
                      if (a.type == SharedAttachmentType.video)
                        const Center(child: Icon(Icons.play_circle_filled_rounded, color: Colors.white, size: 28)),
                    ])
                  : Icon(
                      a.type == SharedAttachmentType.image
                          ? Ionicons.imageOutline
                          : a.type == SharedAttachmentType.video
                              ? Ionicons.videocamOutline
                              : Ionicons.documentOutline,
                      color: theme.colorScheme.onSurfaceVariant, size: 28,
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
class IncomingShareListener extends ConsumerWidget {
  const IncomingShareListener({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<SharedMedia?>(incomingShareProvider, (previous, media) {
      print('[IncomingShareListener] State changed: ${media != null ? "Media received" : "null"}');
      if (media == null) return;
      print('[IncomingShareListener] Showing modal sheet...');
      
      // Add a small delay to ensure the app is fully rendered
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!context.mounted) {
          print('[IncomingShareListener] Context not mounted after delay!');
          return;
        }
        print('[IncomingShareListener] Context mounted, showing bottom sheet');
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) {
            print('[IncomingShareListener] Building IncomingShareSheet');
            return IncomingShareSheet(media: media);
          },
        ).then((_) {
          print('[IncomingShareListener] Modal dismissed');
        });
      });
    });
    return child;
  }
}
