import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../media/widgets/storage_image.dart';
import '../data/business_repository.dart';
import 'catalog_browser_screen.dart' show CatalogItemCard;

/// The owner's catalog (RN ProfileScreen CATALOG section): items and
/// collections, stored in users/{uid}/catalogItems and catalogCollections.
class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  String? _collectionId;

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(currentUidProvider)!;
    final items = ref.watch(catalogProvider(uid));
    final collections =
        ref.watch(catalogCollectionsProvider(uid)).value ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Catalog'),
        actions: [
          IconButton(
            tooltip: 'New collection',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () => _editCollection(null),
          ),
          IconButton(
            tooltip: 'Add item',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _editItem(null, collections),
          ),
        ],
      ),
      body: AsyncValueView(
        value: items,
        onRetry: () => ref.invalidate(catalogProvider(uid)),
        isEmpty: (l) => l.isEmpty && collections.isEmpty,
        empty: EmptyState(
          icon: Icons.storefront_outlined,
          title: 'No items yet',
          message: 'Add products or services your customers can browse.',
          actionLabel: 'Add item',
          action: () => _editItem(null, collections),
        ),
        data: (all) {
          final visible = all
              .where(
                (i) => _collectionId == null || i.collectionId == _collectionId,
              )
              .toList();
          return Column(
            children: [
              if (collections.isNotEmpty)
                SizedBox(
                  height: 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: Gap.lg,
                      vertical: Gap.sm,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.sm),
                        child: ChoiceChip(
                          label: Text('All (${all.length})'),
                          selected: _collectionId == null,
                          onSelected: (_) =>
                              setState(() => _collectionId = null),
                        ),
                      ),
                      for (final c in collections)
                        Padding(
                          padding: const EdgeInsets.only(right: Gap.sm),
                          child: GestureDetector(
                            onLongPress: () => _collectionActions(c),
                            child: ChoiceChip(
                              label: Text(
                                '${c.emoji ?? '📦'} ${c.name} (${all.where((i) => i.collectionId == c.id).length})',
                              ),
                              selected: _collectionId == c.id,
                              onSelected: (_) =>
                                  setState(() => _collectionId = c.id),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (collections.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                  child: Text(
                    'Long-press a collection to rename or delete it.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              Expanded(
                child: visible.isEmpty
                    ? const EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No items in this collection',
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(
                          Gap.lg,
                          Gap.md,
                          Gap.lg,
                          96,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 220,
                              mainAxisSpacing: Gap.md,
                              crossAxisSpacing: Gap.md,
                              childAspectRatio: 0.72,
                            ),
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final item = visible[i];
                          return Opacity(
                            opacity: item.available ? 1 : 0.5,
                            child: CatalogItemCard(
                              item: item,
                              onTap: () => _editItem(item, collections),
                              trailing: GlassMenuButton<String>(
                                onSelected: (v) => v == 'delete'
                                    ? _deleteItem(item)
                                    : _editItem(item, collections),
                                items: () => const [
                                  GlassMenuItem(
                                    'edit',
                                    'Edit',
                                    icon: Icons.edit_outlined,
                                  ),
                                  GlassMenuItem(
                                    'delete',
                                    'Delete',
                                    icon: Icons.delete_outline_rounded,
                                    destructive: true,
                                    groupStart: true,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editItem(
    CatalogItem? item,
    List<CatalogCollection> collections,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CatalogItemEditor(item: item, collections: collections),
    ),
  );

  Future<void> _deleteItem(CatalogItem item) async {
    final ok = await confirm(
      context,
      title: 'Delete "${item.name}"?',
      message: 'It will no longer appear in your catalog.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runWithProgress(
      context,
      () => ref
          .read(businessRepositoryProvider)
          .deleteItem(ref.read(currentUidProvider)!, item),
    );
  }

  Future<void> _editCollection(CatalogCollection? c) async {
    final name = await promptText(
      context,
      title: c == null ? 'New collection' : 'Rename collection',
      initial: c?.name,
      hint: 'e.g. Beverages, Flowers, Clothing',
      maxLength: 60,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final emoji = c != null
        ? c.emoji
        : await promptText(
            context,
            title: 'Emoji (optional)',
            hint: 'e.g. 🌸 🍹 👗',
            maxLength: 4,
            confirmLabel: 'Done',
          );
    if (!mounted) return;
    await runWithProgress(
      context,
      () => ref
          .read(businessRepositoryProvider)
          .saveCollection(
            ref.read(currentUidProvider)!,
            id: c?.id,
            name: name.trim(),
            emoji: emoji?.trim().isEmpty == true ? null : emoji?.trim(),
          ),
    );
  }

  Future<void> _collectionActions(CatalogCollection c) async {
    final choice = await showChoiceSheet<String>(
      context,
      title: c.name,
      choices: const [
        Choice('rename', 'Rename', icon: Icons.edit_outlined),
        Choice(
          'delete',
          'Delete collection',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (!mounted) return;
    if (choice == 'rename') return _editCollection(c);
    if (choice == 'delete') {
      final ok = await confirm(
        context,
        title: 'Delete "${c.name}"?',
        message: 'Items in it stay in your catalog without a collection.',
        confirmLabel: 'Delete',
        destructive: true,
      );
      if (!ok || !mounted) return;
      final uid = ref.read(currentUidProvider)!;
      final repo = ref.read(businessRepositoryProvider);
      final items = ref.read(catalogProvider(uid)).value ?? const [];
      await runWithProgress(context, () async {
        for (final i in items.where((i) => i.collectionId == c.id)) {
          await repo.saveItem(
            uid,
            id: i.id,
            name: i.name,
            price: i.price,
            description: i.description,
            existingImagePath: i.imagePath,
            collectionId: null,
            available: i.available,
          );
        }
        await repo.deleteCollection(uid, c.id);
      });
      if (_collectionId == c.id) setState(() => _collectionId = null);
    }
  }
}

/// Add or edit one catalog item (RN "Add to Catalog" sheet).
class CatalogItemEditor extends ConsumerStatefulWidget {
  const CatalogItemEditor({super.key, this.item, required this.collections});

  final CatalogItem? item;
  final List<CatalogCollection> collections;

  @override
  ConsumerState<CatalogItemEditor> createState() => _CatalogItemEditorState();
}

class _CatalogItemEditorState extends ConsumerState<CatalogItemEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _price = TextEditingController(text: widget.item?.price);
  late final _description = TextEditingController(
    text: widget.item?.description,
  );
  late String? _collectionId = widget.item?.collectionId;
  late bool _available = widget.item?.available ?? true;
  File? _image;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      imageQuality: 90,
    );
    if (x != null) setState(() => _image = File(x.path));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final nav = Navigator.of(context);
    try {
      await ref
          .read(businessRepositoryProvider)
          .saveItem(
            ref.read(currentUidProvider)!,
            id: widget.item?.id,
            name: _name.text.trim(),
            price: _price.text.trim(),
            description: _description.text.trim().isEmpty
                ? null
                : _description.text.trim(),
            image: _image,
            existingImagePath: widget.item?.imagePath,
            collectionId: _collectionId,
            available: _available,
          );
      nav.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final existing = widget.item?.imagePath;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? 'Add item' : 'Edit item'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(Gap.lg),
          children: [
            Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.md),
                onTap: _pick,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: SizedBox(
                    width: 160,
                    height: 160,
                    child: _image != null
                        ? Image.file(_image!, fit: BoxFit.cover)
                        : existing != null
                        ? StorageImage(existing)
                        : ColoredBox(
                            color: scheme.primary.withValues(alpha: 0.08),
                            child: Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 40,
                              color: scheme.primary,
                            ),
                          ),
                  ),
                ),
              ),
            ),
            Gap.h8,
            Center(
              child: Text(
                _image != null || existing != null
                    ? 'Tap to change'
                    : 'Tap to add photo',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Gap.h16,
            TextFormField(
              controller: _name,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Haircut, T-shirt, Web Design',
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Enter a name' : null,
            ),
            TextFormField(
              controller: _price,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Price',
                hintText: 'e.g. R150, \$25, or Free',
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Enter a price' : null,
            ),
            TextFormField(
              controller: _description,
              maxLength: 1000,
              maxLines: 4,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Optional — what customers should know',
              ),
            ),
            if (widget.collections.isNotEmpty)
              DropdownButtonFormField<String?>(
                initialValue:
                    widget.collections.any((c) => c.id == _collectionId)
                    ? _collectionId
                    : null,
                decoration: const InputDecoration(labelText: 'Collection'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('None (uncategorised)'),
                  ),
                  for (final c in widget.collections)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text('${c.emoji ?? '📦'} ${c.name}'),
                    ),
                ],
                onChanged: (v) => setState(() => _collectionId = v),
              ),
            Gap.h8,
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Available'),
              subtitle: const Text('Hidden from customers when off'),
              value: _available,
              onChanged: (v) => setState(() => _available = v),
            ),
          ],
        ),
      ),
    );
  }
}
