import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../chats/data/chat_repository.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/providers/display_name.dart';
import '../data/business_repository.dart';
import '../../../core/widgets/app_sheet.dart';

/// A business's catalog as a customer sees it (RN CatalogSheet). "Ask about
/// this" sends the item into the direct chat as a catalog card.
class CatalogBrowserScreen extends ConsumerStatefulWidget {
  const CatalogBrowserScreen({super.key, required this.ownerUid});

  final String ownerUid;

  @override
  ConsumerState<CatalogBrowserScreen> createState() => _CatalogBrowserScreenState();
}

class _CatalogBrowserScreenState extends ConsumerState<CatalogBrowserScreen> {
  String? _collectionId;

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(catalogProvider(widget.ownerUid));
    final collections = ref.watch(catalogCollectionsProvider(widget.ownerUid)).value ?? const [];
    final owner = ref.watch(displayNameProvider(widget.ownerUid));
    return Scaffold(
      appBar: AppBar(title: Text(owner.isEmpty ? 'Catalog' : '$owner · Catalog')),
      body: AsyncValueView(
        value: items,
        onRetry: () => ref.invalidate(catalogProvider(widget.ownerUid)),
        isEmpty: (l) => l.where((i) => i.available).isEmpty,
        empty: const EmptyState(icon: Icons.storefront_outlined, title: 'No items yet'),
        data: (all) {
          final visible = all.where((i) => i.available && (_collectionId == null || i.collectionId == _collectionId)).toList();
          return Column(
            children: [
              if (collections.isNotEmpty)
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.sm),
                        child: ChoiceChip(label: const Text('All'), selected: _collectionId == null, onSelected: (_) => setState(() => _collectionId = null)),
                      ),
                      for (final c in collections)
                        Padding(
                          padding: const EdgeInsets.only(right: Gap.sm),
                          child: ChoiceChip(
                            label: Text('${c.emoji ?? '📦'} ${c.name}'),
                            selected: _collectionId == c.id,
                            onSelected: (_) => setState(() => _collectionId = c.id),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(Gap.lg),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: Gap.md,
                    crossAxisSpacing: Gap.md,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, i) => CatalogItemCard(item: visible[i], onTap: () => _details(visible[i])),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _details(CatalogItem item) async {
    final ask = await showAppSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (item.imagePath != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: AspectRatio(aspectRatio: 4 / 3, child: StorageImage(item.imagePath!, fit: BoxFit.cover)),
                ),
              Gap.h12,
              Text(item.name, style: Theme.of(c).textTheme.titleLarge),
              Gap.h4,
              Text(item.price, style: Theme.of(c).textTheme.titleMedium?.copyWith(color: Theme.of(c).colorScheme.primary)),
              if (item.description?.isNotEmpty == true) ...[Gap.h8, Text(item.description!)],
              Gap.h16,
              FilledButton.icon(
                onPressed: () => Navigator.pop(c, true),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Ask about this'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ask != true || !mounted) return;
    final me = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    final router = GoRouter.of(context);
    final chatId = await runWithProgress(context, () async {
      final id = await repo.openDirectChat(widget.ownerUid);
      await repo.sendCatalogItem(id, me, item.toMessage(widget.ownerUid));
      return id;
    }, label: 'Sending...');
    if (chatId != null) router.push(Routes.chat(chatId));
  }
}

/// One catalog tile; also used by the owner's catalog manager.
class CatalogItemCard extends StatelessWidget {
  const CatalogItemCard({super.key, required this.item, this.onTap, this.trailing});

  final CatalogItem item;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: item.imagePath != null
                  ? StorageImage(item.imagePath!, fit: BoxFit.cover)
                  : ColoredBox(
                      color: theme.colorScheme.primary.withValues(alpha: 0.08),
                      child: Icon(Icons.image_outlined, size: 40, color: theme.colorScheme.primary),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(Gap.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                        Text(item.price, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.colorScheme.primary)),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
