import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'app_sheet.dart';

/// One row of a [showGlassMenu] / [showGlassSheet].
class GlassMenuItem<T> {
  const GlassMenuItem(
    this.value,
    this.label, {
    this.icon,
    this.destructive = false,
    this.groupStart = false,
  });
  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;

  /// Draw a separator line above this item.
  final bool groupStart;
}

const _danger = Color(0xFFE5253B);

/// The on-screen rect of the widget that owns [context].
Rect? anchorOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Last tapped round button, so menus opened from it pop out next to it.
abstract final class GlassAnchor {
  static Rect? _rect;
  static DateTime? _at;

  static void set(Rect? r) {
    _rect = r;
    _at = DateTime.now();
  }

  /// The anchor if a button was tapped in the last half second.
  static Rect? take() {
    final at = _at;
    final r = _rect;
    _rect = null;
    _at = null;
    if (at == null ||
        DateTime.now().difference(at) > const Duration(milliseconds: 600)) {
      return null;
    }
    return r;
  }
}

/// WhatsApp-style floating context menu: the screen blurs, an optional
/// [preview] (the pressed message or a chat preview) and [top] row (emoji
/// reactions) sit by the [anchor], and a liquid-glass list of actions pops
/// out from it.
Future<T?> showGlassMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<GlassMenuItem<T>> items,
  Widget? preview,
  Size? previewSize,
  Widget? top,
}) {
  HapticFeedback.mediumImpact();
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, anim, _) => _GlassMenuPage<T>(
        anchor: anchor,
        items: items,
        preview: preview,
        previewSize: previewSize,
        top: top,
        animation: anim,
      ),
    ),
  );
}

class _GlassMenuPage<T> extends StatelessWidget {
  const _GlassMenuPage({
    required this.anchor,
    required this.items,
    required this.animation,
    this.preview,
    this.previewSize,
    this.top,
  });
  final Rect anchor;
  final List<GlassMenuItem<T>> items;
  final Widget? preview;
  final Size? previewSize;
  final Widget? top;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const menuWidth = 250.0;
    const rowH = 44.0;
    final menuH =
        items.length * rowH + items.where((i) => i.groupStart).length * 9 + 12;
    final topH = top == null ? 0.0 : 56.0;
    final pSize = previewSize ?? (preview == null ? Size.zero : anchor.size);

    // Stack top row, preview and menu vertically, kept on screen.
    final safeTop = mq.padding.top + 8;
    final safeBottom = screen.height - mq.padding.bottom - 8;
    final total = topH + (preview == null ? 0 : pSize.height + 8) + menuH + 8;
    var y = preview == null ? anchor.bottom + 6 : anchor.top - topH;
    if (preview == null && y + menuH > safeBottom) y = anchor.top - menuH - 6;
    if (y + total > safeBottom) y = safeBottom - total;
    if (y < safeTop) y = safeTop;
    final menuOnRight = anchor.center.dx > screen.width / 2;
    final menuLeft = menuOnRight
        ? math.max(12.0, math.min(anchor.right, screen.width - 12) - menuWidth)
        : math.min(math.max(12.0, anchor.left), screen.width - menuWidth - 12);
    final previewLeft = preview == null
        ? 0.0
        : (previewSize == null
              ? anchor.left
              : (screen.width - pSize.width) / 2);

    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeIn,
    );
    final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);

    Widget menu = _GlassPanel(
      dark: dark,
      radius: 26,
      child: SizedBox(
        width: menuWidth,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in items) ...[
                if (i.groupStart)
                  Divider(
                    height: 9,
                    thickness: 0.6,
                    indent: 16,
                    endIndent: 16,
                    color: dark ? Colors.white24 : Colors.black12,
                  ),
                _MenuRow(
                  item: i,
                  dark: dark,
                  height: rowH,
                  onTap: () => Navigator.pop(context, i.value),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return Stack(
      children: [
        // Blurred, slightly tinted backdrop; tap to dismiss.
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: FadeTransition(
              opacity: fade,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: ColoredBox(
                  color: (dark ? Colors.black : Colors.white).withValues(
                    alpha: dark ? 0.35 : 0.35,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: y,
          left: 0,
          right: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (top != null)
                Align(
                  alignment: menuOnRight
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ScaleTransition(
                      scale: curve,
                      alignment: menuOnRight
                          ? Alignment.bottomRight
                          : Alignment.bottomLeft,
                      child: SizedBox(height: topH - 8, child: top),
                    ),
                  ),
                ),
              if (top != null) const SizedBox(height: 8),
              if (preview != null)
                Padding(
                  padding: EdgeInsets.only(left: previewLeft),
                  child: ScaleTransition(
                    scale: Tween(begin: 0.96, end: 1.0).animate(fade),
                    child: SizedBox(
                      width: pSize.width,
                      height: pSize.height,
                      child: IgnorePointer(child: preview),
                    ),
                  ),
                ),
              if (preview != null) const SizedBox(height: 8),
              Padding(
                padding: EdgeInsets.only(left: menuLeft),
                child: FadeTransition(
                  opacity: fade,
                  child: ScaleTransition(
                    scale: curve,
                    alignment: menuOnRight
                        ? Alignment.topRight
                        : Alignment.topLeft,
                    child: menu,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({
    required this.item,
    required this.dark,
    required this.height,
    required this.onTap,
  });
  final GlassMenuItem<T> item;
  final bool dark;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = item.destructive
        ? _danger
        : (dark ? Colors.white : Colors.black);
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: 21, color: color),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(fontSize: 16.5, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frosted panel: blur behind, translucent fill, hairline border.
class _GlassPanel extends StatelessWidget {
  const _GlassPanel({
    required this.child,
    required this.dark,
    required this.radius,
  });
  final Widget child;
  final bool dark;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
          color: Color(0x22000000),
          blurRadius: 30,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dark ? const Color(0xCC1E2430) : const Color(0xD9F7F7F8),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: dark ? Colors.white12 : Colors.white70,
              width: 0.8,
            ),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    ),
  );
}

/// WhatsApp "More" sheet: header (avatar + title + round close), then the
/// items in rounded groups (destructive ones in their own group), on glass.
Future<T?> showGlassSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  Widget? leading,
  required List<GlassMenuItem<T>> items,
}) {
  HapticFeedback.selectionClick();
  return showAppSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    builder: (ctx) {
      final dark = Theme.of(ctx).brightness == Brightness.dark;
      final card = dark ? const Color(0xFF232A36) : Colors.white;
      final groups = <List<GlassMenuItem<T>>>[[]];
      for (final i in items) {
        final startNew =
            groups.last.isNotEmpty &&
            (i.groupStart || (i.destructive && !groups.last.last.destructive));
        if (startNew) groups.add([]);
        groups.last.add(i);
      }
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            color: dark ? const Color(0xE6151A22) : const Color(0xEDF2F2F4),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (leading != null) ...[
                          leading,
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (title != null)
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              if (message != null)
                                Text(
                                  message,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: Theme.of(ctx)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Material(
                          color: card,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.pop(ctx),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(Icons.close_rounded, size: 22),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    for (final g in groups) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Material(
                          color: card,
                          child: Column(
                            children: [
                              for (var k = 0; k < g.length; k++) ...[
                                if (k > 0)
                                  Divider(
                                    height: 0.5,
                                    thickness: 0.5,
                                    indent: 54,
                                    color: Theme.of(ctx).dividerColor
                                        .withValues(alpha: 0.5),
                                  ),
                                InkWell(
                                  onTap: () => Navigator.pop(ctx, g[k].value),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 14,
                                    ),
                                    child: Row(
                                      children: [
                                        if (g[k].icon != null) ...[
                                          Icon(
                                            g[k].icon,
                                            size: 22,
                                            color: g[k].destructive
                                                ? _danger
                                                : null,
                                          ),
                                          const SizedBox(width: 16),
                                        ],
                                        Expanded(
                                          child: Text(
                                            g[k].label,
                                            style: TextStyle(
                                              fontSize: 16.5,
                                              color: g[k].destructive
                                                  ? _danger
                                                  : null,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Drop-in for PopupMenuButton: an icon that opens the glass menu next to it.
class GlassMenuButton<T> extends StatelessWidget {
  const GlassMenuButton({
    super.key,
    required this.items,
    required this.onSelected,
    this.icon = const Icon(Icons.more_horiz_rounded),
    this.tooltip = 'More',
    this.onOpened,
    this.onCanceled,
  });

  final List<GlassMenuItem<T>> Function() items;
  final ValueChanged<T> onSelected;
  final Widget icon;
  final String tooltip;
  final VoidCallback? onOpened;
  final VoidCallback? onCanceled;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: icon,
    onPressed: () async {
      final anchor = anchorOf(context);
      if (anchor == null) return;
      onOpened?.call();
      final v = await showGlassMenu<T>(context, anchor: anchor, items: items());
      if (v == null) {
        onCanceled?.call();
      } else {
        onSelected(v);
      }
    },
  );
}
