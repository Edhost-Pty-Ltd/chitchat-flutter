import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/sticker_cache.dart';
import '../data/sticker_repository.dart';
import '../domain/sticker.dart';
import '../domain/sticker_packs.dart';
import '../screens/sticker_editor_screen.dart';
import 'pack_sticker_view.dart';
import 'sticker_view.dart';

/// Picks a photo or video from the gallery and opens the sticker editor.
/// Returns the saved sticker, or null.
Future<Sticker?> createStickerFlow(BuildContext context) async {
  File? file;
  var isVideo = false;
  if (PlatformInfo.lacksApplePlugins || kIsWeb) {
    final picked = await FilePicker.pickFiles(type: FileType.media);
    final f = picked.isEmpty ? null : picked.first;
    if (f?.path == null) return null;
    file = File(f!.path!);
    isVideo = (lookupMimeType(f.path!) ?? '').startsWith('video/');
  } else {
    final x = await ImagePicker().pickMedia();
    if (x == null) return null;
    file = File(x.path);
    isVideo = (lookupMimeType(x.path) ?? '').startsWith('video/');
  }
  if (!context.mounted) return null;
  final editor = StickerEditorScreen(file: file, isVideo: isVideo);
  return usesModalSheets(context)
      ? showModalScreen<Sticker>(context, editor)
      : Navigator.of(context, rootNavigator: true).push<Sticker>(
          MaterialPageRoute(fullscreenDialog: true, builder: (_) => editor),
        );
}

/// Shows the long-press context sheet for a sticker in my collection.
/// Options: send it now, or remove it from my collection.
Future<void> showMyStickerSheet(
  BuildContext context,
  WidgetRef ref,
  Sticker sticker, {
  required VoidCallback onSend,
}) async {
  await showAppSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant
                    .withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Preview
            StickerView(sticker: sticker, size: 120, animate: true),
            const SizedBox(height: 16),
            // Send
            ListTile(
              leading: const Icon(Icons.send_rounded),
              title: const Text('Send sticker'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                onSend();
              },
            ),
            // Remove
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(ctx).colorScheme.error,
              ),
              title: Text(
                'Remove from my stickers',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                final ok = await confirm(
                  context,
                  title: 'Remove sticker?',
                  message: 'It is removed from your collection. Stickers you already sent stay in those chats.',
                  confirmLabel: 'Remove',
                );
                if (!ok) return;
                final uid = ref.read(currentUidProvider);
                if (uid == null) return;
                try {
                  await ref
                      .read(stickerRepositoryProvider)
                      .remove(uid, sticker.id);
                  if (context.mounted) showSnack(context, 'Sticker removed');
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

/// My stickers in a grid: "Create sticker" first, then a Recent row and all
/// the stickers (newest first).
/// - Tap → sends the sticker.
/// - Long-press → shows a sheet: Send / Remove.
class StickerPanel extends ConsumerStatefulWidget {
  const StickerPanel({super.key, required this.onPick, this.showPacks = true});

  final ValueChanged<Sticker> onPick;

  /// Built-in packs. Off for statuses, which store the sticker's file path.
  final bool showPacks;

  static const tile = 84.0;

  @override
  ConsumerState<StickerPanel> createState() => _StickerPanelState();
}

class _StickerPanelState extends ConsumerState<StickerPanel> {
  static const tile = StickerPanel.tile;

  /// 'mine' or a [StickerPack] id.
  String _tab = 'mine';

  ValueChanged<Sticker> get onPick => widget.onPick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Warm the first page of my stickers when the panel first opens.
    // We track this with a flag so it only fires once per panel instance,
    // not on every dependency change (which would re-warm on every rebuild).
    if (!_warmed) {
      _warmed = true;
      final stickers = ref.read(myStickersProvider).value;
      if (stickers != null && stickers.isNotEmpty) {
        // Schedule off-frame so the panel renders first, then warms.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(stickerCacheProvider).warmBatch(stickers, context);
          }
        });
      }
    }
  }

  bool _warmed = false;

  @override
  Widget build(BuildContext context) {
    final stickers = ref.watch(myStickersProvider);
    final recentIds = ref.watch(recentStickersProvider);
    final scheme = Theme.of(context).colorScheme;
    final all = stickers.value ?? const <Sticker>[];
    final byId = {for (final s in all) s.id: s};
    final recent = [
      for (final id in recentIds)
        if (byId[id] != null) byId[id]!,
    ];

    void pick(Sticker s) {
      ref.read(recentStickersProvider.notifier).used(s.id);
      onPick(s);
    }

    Future<void> create() async {
      final s = await createStickerFlow(context);
      if (s != null && context.mounted) {
        showSnack(context, 'Sticker saved to your collection');
      }
    }

    // Per-sticker cell: tap sends, long-press shows options sheet.
    Widget cell(Sticker s) => GestureDetector(
      onTap: () => pick(s),
      onLongPress: () =>
          showMyStickerSheet(context, ref, s, onSend: () => pick(s)),
      child: Semantics(
        button: true,
        label: 'Sticker',
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.all(6),
          // animate: false so a full grid doesn't play 50 videos at once.
          child: StickerView(sticker: s, size: tile, animate: false),
        ),
      ),
    );

    final createTile = Semantics(
      button: true,
      label: 'Create sticker',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: create,
        child: CustomPaint(
          painter: _DashedBorder(scheme.primary.withValues(alpha: 0.7)),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 30, color: scheme.primary),
                const SizedBox(height: 2),
                Text(
                  'Create',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final tabs = SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        children: [
          for (final (id, label, icon) in [
            ('mine', 'My stickers', Icons.collections_outlined),
            if (widget.showPacks)
              for (final p in StickerPack.all) (p.id, p.name, p.icon),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('sticker-tab-$id'),
                avatar: Icon(icon, size: 16),
                label: Text(label),
                selected: _tab == id,
                onSelected: (_) => setState(() => _tab = id),
              ),
            ),
        ],
      ),
    );

    final pack = widget.showPacks ? StickerPack.byId(_tab) : null;
    if (pack != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          tabs,
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 96,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: pack.items.length,
              itemBuilder: (_, i) {
                final item = pack.items[i];
                return GestureDetector(
                  onTap: () => onPick(Sticker.fromPack(pack.id, item.id)),
                  child: Container(
                    key: ValueKey('pack-${pack.id}-${item.id}'),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.35,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: PackStickerView(
                      pack: pack.id,
                      id: item.id,
                      size: tile,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showPacks) tabs,
        if (recent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Text(
              'Recent',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => pick(recent[i]),
                onLongPress: () => showMyStickerSheet(
                  context,
                  ref,
                  recent[i],
                  onSend: () => pick(recent[i]),
                ),
                child: SizedBox(
                  width: 64,
                  child: StickerView(
                    sticker: recent[i],
                    size: 64,
                    animate: false,
                  ),
                ),
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Text(
            'My stickers',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: stickers.isLoading && all.isEmpty
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
              : all.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sticky_note_2_outlined,
                        size: 48,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No stickers yet',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: create,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Create one'),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 96,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: all.length + 1,
                  itemBuilder: (_, i) => i == 0 ? createTile : cell(all[i - 1]),
                ),
        ),
      ],
    );
  }
}

/// Rounded dashed outline of the "Create sticker" tile.
class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      );
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
