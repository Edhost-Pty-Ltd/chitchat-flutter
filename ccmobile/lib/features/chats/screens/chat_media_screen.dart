import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/media_service.dart';
import '../../../core/platform/desktop_files.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../media/screens/chat_media_viewer.dart' show chatMediaViewerRoute;
import '../../media/widgets/storage_image.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';

final _chatMediaProvider = FutureProvider.autoDispose.family<List<ChatMessage>, String>(
  (ref, chatId) => ref.watch(chatRepositoryProvider).mediaMessages(chatId),
);

/// Shared media in a chat: photos and videos as a grid, documents and voice
/// notes as lists (RN ContactProfileScreen media grid).
class ChatMediaScreen extends ConsumerWidget {
  const ChatMediaScreen({super.key, required this.chatId});

  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(_chatMediaProvider(chatId));
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Media'),
          bottom: const TabBar(tabs: [Tab(text: 'Media'), Tab(text: 'Docs')]),
        ),
        body: AsyncValueView(
          value: media,
          onRetry: () => ref.invalidate(_chatMediaProvider(chatId)),
          data: (all) {
            final visual = all.where((m) => m.type == MessageType.image || m.type == MessageType.video).toList();
            final docs = all.where((m) => m.type == MessageType.file || m.type == MessageType.voice).toList();
            return TabBarView(children: [
              visual.isEmpty
                  ? const EmptyState(icon: Icons.photo_library_outlined, title: 'No media shared yet')
                  : GridView.builder(
                      padding: const EdgeInsets.all(2),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140, mainAxisSpacing: 2, crossAxisSpacing: 2),
                      itemCount: visual.length,
                      itemBuilder: (context, i) {
                        final m = visual[i];
                        final isVideo = m.type == MessageType.video;
                        final preview = isVideo ? m.media!.thumbPath : m.media!.path;
                        return GestureDetector(
                          // The same viewer as the chat: swipe between them, swipe down to close.
                          onTap: () => Navigator.of(context).push(chatMediaViewerRoute(items: visual, initial: i, chatId: chatId)),
                          child: Stack(fit: StackFit.expand, children: [
                            if (preview != null)
                              StorageImage(preview)
                            else
                              ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                            if (isVideo) const Center(child: Icon(Icons.play_circle_fill, color: Colors.white, size: 36)),
                          ]),
                        );
                      },
                    ),
              docs.isEmpty
                  ? const EmptyState(icon: Icons.description_outlined, title: 'No documents shared yet')
                  : ListView.separated(
                      itemCount: docs.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) => _DocTile(message: docs[i]),
                    ),
            ]);
          },
        ),
      ),
    );
  }
}

class _DocTile extends ConsumerWidget {
  const _DocTile({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = message.media!;
    final voice = message.type == MessageType.voice;
    final name = voice ? 'Voice message' : (media.fileName ?? 'Document');
    final details = [
      if (voice && media.durationMs != null) durationLabel(Duration(milliseconds: media.durationMs!)),
      if (media.size != null) fileSizeLabel(media.size),
      if (message.createdAt != null) daySeparator(message.createdAt!),
    ].join(' · ');
    return ListTile(
      leading: CircleAvatar(child: Icon(voice ? Icons.mic_none : Icons.insert_drive_file_outlined)),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details),
      contentPadding: const EdgeInsets.symmetric(horizontal: Gap.lg),
      onTap: () async {
        final file = await runWithProgress(
          context,
          () => ref.read(mediaServiceProvider).download(media.path, fileName: voice ? '${message.id}.m4a' : media.fileName),
          label: 'Downloading...',
        );
        if (file == null) return;
        final opened = await DesktopFiles.open(file.path);
        if (!opened && context.mounted) showSnack(context, 'No app on this device can open this file');
      },
    );
  }
}
