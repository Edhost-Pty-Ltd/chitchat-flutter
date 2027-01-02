import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_menu.dart';
import 'responsive_layout.dart';

/// Desktop layout (WhatsApp for Mac): compact headers with a centred title,
/// small buttons and a slim search field.
bool _desk(BuildContext context) => ResponsiveLayout.isDesktop(context);

/// WhatsApp-style (iOS) building blocks used by the tab screens: round
/// floating buttons over a large bold title, a pill search field, and
/// grouped rounded sections. Colours always come from the app theme.

/// Page background behind grouped cards (very light grey, dark in dark mode).
Color groupedBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF0B0F17)
    : const Color(0xFFF3F4F6);

/// Card colour on a grouped page.
Color groupedCard(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF161C27)
    : Colors.white;

/// Round button: light (surface) or filled with the brand colour.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.filled = false,
    this.size = 44,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final desk = _desk(context);
    final size = desk ? 30.0 : this.size;
    final bg = filled
        ? scheme.primary
        : desk
        ? (dark ? const Color(0xFF353535) : const Color(0xFFE9E7E4))
        : (dark ? const Color(0xFF1F2633) : Colors.white);
    final fg = filled ? scheme.onPrimary : scheme.onSurface;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        elevation: dark || desk ? 0 : 1.5,
        shadowColor: Colors.black26,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  // Menus opened from here pop out next to this button.
                  GlassAnchor.set(anchorOf(context));
                  onPressed!();
                },
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: fg, size: size * (desk ? 0.58 : 0.5)),
          ),
        ),
      ),
    );
  }
}

/// Top row of round buttons (left group, right group). On desktop the
/// [title] sits centred between them (WhatsApp for Mac); on phones the title
/// is the [LargeTitle] underneath instead.
class TopButtonsBar extends StatelessWidget {
  const TopButtonsBar({
    super.key,
    this.leading = const [],
    this.trailing = const [],
    this.title,
  });
  final List<Widget> leading;
  final List<Widget> trailing;
  final String? title;

  @override
  Widget build(BuildContext context) {
    if (_desk(context)) {
      return SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (title != null)
                Text(
                  title!,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              Row(
                children: [
                  ...leading.expand((w) => [w, const SizedBox(width: 8)]),
                  const Spacer(),
                  ...trailing.expand((w) => [const SizedBox(width: 8), w]),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          ...leading.expand((w) => [w, const SizedBox(width: 10)]),
          const Spacer(),
          ...trailing.expand((w) => [const SizedBox(width: 10), w]),
        ],
      ),
    );
  }
}

/// "Chats", "Calls", "Settings" — big bold title.
class LargeTitle extends StatelessWidget {
  const LargeTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => _desk(context)
      // Desktop: the title is in the header row (TopButtonsBar.title).
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        );
}

/// Rounded grey search field.
class SearchPill extends StatelessWidget {
  const SearchPill({
    super.key,
    this.hint = 'Search',
    this.onChanged,
    this.controller,
    this.onTap,
    this.readOnly = false,
  });
  final String hint;
  final ValueChanged<String>? onChanged;
  final TextEditingController? controller;
  final VoidCallback? onTap;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final desk = _desk(context);
    final fontSize = desk ? 13.5 : 16.0;
    return Padding(
      padding: desk
          ? const EdgeInsets.fromLTRB(12, 0, 12, 10)
          : const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        height: desk ? 32 : 40,
        decoration: BoxDecoration(
          color: desk
              ? (dark ? const Color(0xFF2E2E2E) : const Color(0xFFEDEBE8))
              : (dark ? const Color(0xFF1F2633) : const Color(0xFFEEF0F3)),
          borderRadius: BorderRadius.circular(desk ? 16 : 20),
          border: desk
              ? Border.all(
                  color: dark
                      ? const Color(0xFF3A3A3A)
                      : const Color(0xFFE0DDD9),
                )
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: desk ? 16 : 21, color: muted),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                readOnly: readOnly,
                onTap: onTap,
                onChanged: onChanged,
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: fontSize),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: hint,
                  hintStyle: TextStyle(color: muted, fontSize: fontSize),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One rounded card holding a column of rows, separated by inset dividers.
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
  });
  final List<Widget> children;
  final String? header;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final divider = Theme.of(context).dividerColor.withValues(alpha: 0.5);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Divider(height: 0.5, thickness: 0.5, indent: 58, color: divider),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                header!.toUpperCase(),
                style: TextStyle(
                  fontSize: 12.5,
                  color: muted,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Material(
              color: groupedCard(context),
              child: Column(children: rows),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                footer!,
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// A row in a [GroupedSection]: icon, label, optional value, chevron.
class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.destructive = false,
    this.chevron = true,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;
  final bool destructive;
  final bool chevron;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = destructive ? const Color(0xFFE84343) : scheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(
              icon,
              size: 24,
              color: destructive ? color : (iconColor ?? scheme.onSurface),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 16.5, color: color),
              ),
            ),
            if (value != null) ...[
              Text(
                value!,
                style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 6),
            ],
            if (chevron && !destructive)
              Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
          ],
        ),
      ),
    );
  }
}

/// Space under lists so the floating tab bar never covers the last row.
const tabBarClearance = SliverToBoxAdapter(child: SizedBox(height: 110));
