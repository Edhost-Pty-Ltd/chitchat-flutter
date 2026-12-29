import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/platform_info.dart';
import 'responsive_layout.dart';

/// A sheet that suits the screen: a bottom sheet on phones, a centred modal
/// card on desktop and in wide browser windows (macOS / WhatsApp Desktop
/// style). Same parameters as [showModalBottomSheet], so call sites only
/// change the function name. Esc or a click outside closes the modal.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  Color? backgroundColor,
  bool? showDragHandle,
  bool useRootNavigator = false,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  Color? barrierColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
  RouteSettings? routeSettings,
}) {
  if (!usesModalSheets(context)) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      backgroundColor: backgroundColor,
      showDragHandle: showDragHandle,
      useRootNavigator: useRootNavigator,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      barrierColor: barrierColor,
      shape: shape,
      constraints: constraints,
      routeSettings: routeSettings,
    );
  }
  return showDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.45),
    routeSettings: routeSettings,
    builder: (ctx) => _SheetModal(
      backgroundColor: backgroundColor,
      child: Builder(builder: builder),
    ),
  );
}

/// Desktop apps and wide windows show sheets as modals.
bool usesModalSheets(BuildContext context) =>
    PlatformInfo.isDesktop ||
    (PlatformInfo.isWeb && ResponsiveLayout.of(context) != ScreenProfile.mobile);

class _SheetModal extends StatelessWidget {
  const _SheetModal({required this.child, this.backgroundColor});
  final Widget child;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    // A transparent sheet draws its own card; otherwise the modal is the card.
    final transparent = backgroundColor == Colors.transparent;
    final card = backgroundColor ?? (dark ? const Color(0xFF262626) : Colors.white);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: (size.height * 0.82).clamp(320.0, 820.0),
          ),
          child: Material(
            color: transparent ? Colors.transparent : card,
            elevation: transparent ? 0 : 24,
            shadowColor: Colors.black54,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: transparent
                  ? BorderSide.none
                  : BorderSide(color: dark ? const Color(0xFF3A3A3A) : const Color(0xFFE5E2DE)),
            ),
            // Sheet content often reads the keyboard inset at the bottom;
            // in a centred modal there is none to make room for.
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: true,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}


/// A route that opens as a centred modal card on desktop and in wide
/// browser windows (New chat, New group), and as a normal page on phones.
/// Use from GoRoute.pageBuilder.
Page<T> adaptiveModalPage<T>(BuildContext context, GoRouterState state, Widget child) {
  if (!usesModalSheets(context)) return MaterialPage<T>(key: state.pageKey, child: child);
  return _ModalPage<T>(key: state.pageKey, child: child);
}

/// A route page that is a bottom sheet on phones (over the page under it)
/// and a centred modal card on desktop and wide windows.
Page<T> adaptiveSheetPage<T>(BuildContext context, GoRouterState state, Widget child) {
  if (usesModalSheets(context)) return _ModalPage<T>(key: state.pageKey, child: child);
  return _SheetPage<T>(key: state.pageKey, child: child);
}

class _SheetPage<T> extends Page<T> {
  const _SheetPage({super.key, required this.child});
  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => ModalBottomSheetRoute<T>(
        settings: this,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        useSafeArea: true,
        builder: (_) => child,
      );
}

class _ModalPage<T> extends Page<T> {
  const _ModalPage({super.key, required this.child});
  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => DialogRoute<T>(
        context: context,
        settings: this,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (_) => _SheetModal(
          // The screen's own Scaffold/AppBar sits inside the card.
          child: SizedBox(height: (MediaQuery.sizeOf(context).height * 0.82).clamp(320.0, 820.0), child: child),
        ),
      );
}


/// Open a full screen (profile, group info) as a centred modal card on
/// desktop and in wide browser windows. Phones should keep pushing the
/// route; this returns null there without opening anything.
Future<T?> showModalScreen<T>(BuildContext context, Widget screen) {
  if (!usesModalSheets(context)) return Future.value();
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => _SheetModal(
      child: SizedBox(
        height: (MediaQuery.sizeOf(ctx).height * 0.82).clamp(320.0, 820.0),
        child: screen,
      ),
    ),
  );
}
