import 'package:material_ui/material_ui.dart';

import 'responsive_layout.dart';

/// Desktop (WhatsApp for Mac): a tab's list at a fixed width on the left and
/// its detail pane filling the rest. Phones and tablets get the list alone.
class DesktopSplit extends StatelessWidget {
  const DesktopSplit({super.key, required this.list, required this.detail});
  final Widget list;
  final Widget detail;

  @override
  Widget build(BuildContext context) {
    if (!ResponsiveLayout.isDesktop(context)) return list;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(children: [
      SizedBox(width: ResponsiveLayout.listPanelWidth, child: list),
      VerticalDivider(width: 1, thickness: 1, color: dark ? const Color(0xFF2A2A2A) : const Color(0xFFE5E2DE)),
      Expanded(
        child: ColoredBox(
          color: desktopDetailBackground(context),
          child: detail,
        ),
      ),
    ]);
  }
}

/// Background of the right-hand pane.
Color desktopDetailBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF161717) : const Color(0xFFF7F5F3);

/// Muted line pinned to the bottom of a detail pane, with a lock.
class DesktopPaneFooter extends StatelessWidget {
  const DesktopPaneFooter(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark ? const Color(0xFF7D7D7D) : const Color(0xFF8696A0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.lock_rounded, size: 12, color: muted),
        const SizedBox(width: 6),
        Flexible(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 11.5))),
      ]),
    );
  }
}

/// Square action tile of the Calls pane (Start call, New call link, ...).
class DesktopActionTile extends StatefulWidget {
  const DesktopActionTile({super.key, required this.icon, required this.label, required this.onTap, this.accent});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? accent;

  @override
  State<DesktopActionTile> createState() => _DesktopActionTileState();
}

class _DesktopActionTileState extends State<DesktopActionTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF2E2E2E) : Colors.white;
    final hover = dark ? const Color(0xFF383838) : const Color(0xFFEFECE8);
    final fg = Theme.of(context).colorScheme.onSurface;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 96,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: _hover ? hover : bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: dark ? const Color(0xFF3A3A3A) : const Color(0xFFE5E2DE)),
              ),
              child: Icon(widget.icon, size: 24, color: widget.accent ?? fg),
            ),
            const SizedBox(height: 10),
            Text(widget.label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: fg)),
          ]),
        ),
      ),
    );
  }
}
