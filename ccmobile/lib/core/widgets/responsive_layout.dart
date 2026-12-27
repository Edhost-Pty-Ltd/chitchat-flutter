import 'package:flutter/widgets.dart';

/// Screen classes used to switch navigation and content layouts.
enum ScreenProfile { mobile, tablet, desktop }

/// Breakpoints (RN SidebarNav used 768 px; the wider 1024 px split keeps
/// three-pane room on desktop while tablets stay single-column + rail).
abstract final class ResponsiveLayout {
  static const mobileMax = 600.0;
  static const tabletMax = 1024.0;

  /// Fixed master (chat list) panel width on desktop.
  static const listPanelWidth = 340.0;

  static ScreenProfile of(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w > tabletMax) return ScreenProfile.desktop;
    if (w >= mobileMax) return ScreenProfile.tablet;
    return ScreenProfile.mobile;
  }

  static bool isDesktop(BuildContext context) =>
      of(context) == ScreenProfile.desktop;
  static bool isTablet(BuildContext context) =>
      of(context) == ScreenProfile.tablet;
  static bool isMobile(BuildContext context) =>
      of(context) == ScreenProfile.mobile;

  /// Two-pane (master-detail) is worth it from this width up.
  static bool showsSplit(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 900;
}

/// Keeps a page's content at a readable width on desktop and wide windows
/// (centred, [maxWidth] wide); on phones it changes nothing.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child, this.maxWidth = 680, this.alignment = Alignment.topCenter});
  final Widget child;
  final double maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => Align(
        alignment: alignment,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
