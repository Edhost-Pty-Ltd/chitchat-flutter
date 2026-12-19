import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../widgets/status_thumb.dart';
import 'status_viewer_screen.dart';

/// Status archive: my statuses after they expired, kept for 30 days and only
/// visible to me. Grid of thumbnails with date and view count; tap to replay,
/// long-press to delete.
class StatusArchiveScreen extends ConsumerWidget {
  const StatusArchiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archive = ref.watch(statusArchiveProvider);
    final width = MediaQuery.sizeOf(context).width;
    // Phones: 3 across. Wider windows fit more, ~150 px each.
    final columns = width < ResponsiveLayout.mobileMax ? 3 : (width / 150).floor().clamp(3, 8);

    return Scaffold(
      backgroundColor: groupedBackground(context),
      appBar: AppBar(title: const Text('Status archive')),
      body: archive.when(
        loading: () => const Center(child: CircularProgressIndicator.adaptive()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(statusArchiveProvider)),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No archived statuses',
              message: 'Your status updates are saved here for 30 days after they disappear. Only you can see them.',
            );
          }
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  'Only you can see your archive. Statuses are kept for 30 days.',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 40),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                  childAspectRatio: 9 / 14,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _ArchiveTile(
                  item: items[i],
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => StatusViewerScreen(
                        ownerUid: items[i].ownerId,
                        archived: items,
                        startStatusId: items[i].id,
                      ),
                    ),
                  ),
                  onLongPress: () => _delete(context, ref, items[i]),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, StatusItem item) async {
    final ok = await confirm(
      context,
      title: 'Delete from archive?',
      message: 'This status will be removed from your archive for good.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(
      context,
      () => ref.read(statusRepositoryProvider).deleteArchived(ref.read(currentUidProvider)!, item),
    );
  }
}

class _ArchiveTile extends StatelessWidget {
  const _ArchiveTile({required this.item, required this.onTap, required this.onLongPress});

  final StatusItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final date = item.createdAt == null ? '' : DateFormat('d MMM').format(item.createdAt!);
    final views = item.viewCount ?? 0;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(fit: StackFit.expand, children: [
        StatusThumb(item: item, textSize: 13),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.center,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black54],
            ),
          ),
        ),
        Positioned(
          left: 6,
          top: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(8)),
            child: Text(date, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ),
        Positioned(
          left: 6,
          bottom: 6,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.visibility_outlined, color: Colors.white, size: 13),
            const SizedBox(width: 3),
            Text('$views', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }
}
