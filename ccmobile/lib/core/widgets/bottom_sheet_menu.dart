import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import 'app_sheet.dart';

/// One row of a [showSheetMenu].
class SheetAction<T> {
  const SheetAction(
    this.value,
    this.label, {
    this.icon,
    this.subtitle,
    this.destructive = false,
    this.trailing,
  });
  final T value;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final bool destructive;
  final Widget? trailing;
}

/// One tile of a [showTileSheet] (the composer's "+" grid).
class SheetTile<T> {
  const SheetTile({required this.value, required this.icon, required this.label, required this.colour});
  final T value;
  final IconData icon;
  final String label;
  final Color colour;
}

/// WhatsApp-style dark rounded bottom sheet with icon rows; destructive
/// actions drop into their own group at the bottom.
Future<T?> showSheetMenu<T>(
  BuildContext context, {
  String? title,
  Widget? leading,
  Widget? header,
  Widget? footer,
  required List<SheetAction<T>> actions,
}) {
  HapticFeedback.mediumImpact();
  return showAppSheet<T>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final dark = theme.brightness == Brightness.dark;
      final card = dark ? const Color(0xFF161C27) : Colors.white;
      final groups = <List<SheetAction<T>>>[[]];
      for (final a in actions) {
        if (groups.last.isNotEmpty && a.destructive && !groups.last.last.destructive) groups.add([]);
        groups.last.add(a);
      }
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Container(
          color: dark ? const Color(0xF20B0F17) : const Color(0xFFF3F4F6),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: Gap.sm),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  if (header != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: header,
                    ),
                  if (title != null || leading != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: Row(children: [
                        if (leading != null) ...[leading, Gap.w12],
                        if (title != null)
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ]),
                    ),
                  ],
                  for (final g in groups) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.lg),
                      child: Material(
                        color: card,
                        child: Column(
                          children: [
                            for (var i = 0; i < g.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 0.5,
                                  thickness: 0.5,
                                  indent: 56,
                                  color: theme.dividerColor.withValues(alpha: 0.5),
                                ),
                              _MenuRow(action: g[i], card: card),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Gap.h12,
                  ],
                  ?footer,
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.action, required this.card});
  final SheetAction<T> action;
  final Color card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = theme.colorScheme.error;
    final colour = action.destructive ? danger : theme.colorScheme.onSurface;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.pop(context, action.value);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 13),
        child: Row(children: [
          if (action.icon != null) ...[
            Icon(action.icon, size: 23, color: colour),
            Gap.w16,
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(action.label, style: TextStyle(fontSize: 16.5, color: colour, fontWeight: FontWeight.w500)),
                if (action.subtitle != null)
                  Text(
                    action.subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          ?action.trailing,
        ]),
      ),
    );
  }
}

/// Grid of coloured action tiles (3 per row), used for the composer's "+"
/// attach menu and the status picker's tool grid.
Future<T?> showTileSheet<T>(
  BuildContext context, {
  String? title,
  required List<SheetTile<T>> tiles,
}) {
  HapticFeedback.selectionClick();
  return showAppSheet<T>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final dark = theme.brightness == Brightness.dark;
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Container(
          color: dark ? const Color(0xF20B0F17) : const Color(0xFFF3F4F6),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: Gap.md),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.sm),
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: Gap.sm,
                    crossAxisSpacing: Gap.sm,
                    childAspectRatio: 0.95,
                    children: [
                      for (final t in tiles)
                        _MenuTile(tile: t, dark: dark),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _MenuTile<T> extends StatelessWidget {
  const _MenuTile({required this.tile, required this.dark});
  final SheetTile<T> tile;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.lg),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.pop(context, tile.value);
      },
      child: Material(
        color: dark ? const Color(0xFF161C27) : Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: Padding(
          padding: const EdgeInsets.all(Gap.sm),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: tile.colour.withValues(alpha: dark ? 0.30 : 0.14),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(tile.icon, color: tile.colour, size: 26),
              ),
              Gap.h8,
              Text(
                tile.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
