import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform/platform_info.dart';
import '../core/routing/routes.dart';
import '../core/widgets/avatar.dart';
import '../core/widgets/responsive_layout.dart';
import '../features/auth/providers/session.dart';
import '../features/calls/data/call_repository.dart';
import '../features/chats/providers/chat_providers.dart';
import '../features/devices/widgets/companion_account_sheet.dart';
import '../features/status/data/status_repository.dart';
import 'brand_config.dart';

/// Bottom tabs in RN order (components/index.tsx TABS). Which ones exist
/// depends on the app's feature flags.
enum HomeTab {
  // Ionicons, the same set as the RN tab bar (components/index.tsx TABS).
  updates('Updates', Ionicons.apertureOutline, Ionicons.aperture),
  calls('Calls', Ionicons.callOutline, Ionicons.call),
  calendar('Calendar', Ionicons.calendarOutline, Ionicons.calendar),
  chats('Chats', Ionicons.chatbubblesOutline, Ionicons.chatbubbles),
  dashboard('Tools', Ionicons.storefrontOutline, Ionicons.storefront),
  you('Settings', Ionicons.settingsOutline, Ionicons.settings);

  const HomeTab(this.label, this.icon, this.activeIcon);

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Floating liquid-glass tab bar on phones, navigation rail on wide screens
/// (RN SidebarNav at 768 px). Tab content scrolls underneath the glass.
class HomeShell extends ConsumerWidget {
  const HomeShell({
    super.key,
    required this.shell,
    required this.child,
    required this.tabs,
  });

  final StatefulNavigationShell shell;
  final Widget child;
  final List<HomeTab> tabs;

  void _go(int index) {
    if (index != shell.currentIndex) HapticFeedback.selectionClick();
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badges = [for (final t in tabs) _badge(ref, t)];
    final me = ref.watch(meProvider);
    final profile = ResponsiveLayout.of(context);
    if (profile == ScreenProfile.desktop) {
      // Desktop (WhatsApp for Mac layout): labelled sidebar, then the tab's
      // own list and detail panes. macOS also gets the native menu bar.
      final body = Scaffold(
        body: Row(
          children: [
            _SidebarRail(
              tabs: tabs,
              badges: badges,
              index: shell.currentIndex,
              onSelect: _go,
              accent: ref.watch(brandProvider).accent,
              myName: me.bestName,
              myPhotoPath: me.photoPath,
              onArchived: () => context.push(Routes.archived),
              // A linked computer has no settings: the account modal instead.
              onYou: PlatformInfo.isCompanion ? () => showCompanionAccount(context) : null,
            ),
            Expanded(child: child),
          ],
        ),
      );
      // Windows / Linux: no native menu bar, but the same keyboard shortcuts
      // with Ctrl (WhatsApp for Windows).
      if (PlatformInfo.isWindows || PlatformInfo.isLinux) {
        int? at(HomeTab t) => tabs.contains(t) ? tabs.indexOf(t) : null;
        void tab(HomeTab t) {
          final i = at(t);
          if (i != null) _go(i);
        }
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => context.push(Routes.newChat),
            const SingleActivator(LogicalKeyboardKey.keyN, control: true, shift: true): () => context.push(Routes.newGroup),
            const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => tab(HomeTab.chats),
            const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => tab(HomeTab.updates),
            const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => tab(HomeTab.calls),
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
                PlatformInfo.isCompanion ? showCompanionAccount(context) : tab(HomeTab.you),
          },
          child: Focus(autofocus: true, child: body),
        );
      }
      if (!PlatformInfo.isMacOS) return body;
      return _MacMenuBar(
        appName: ref.watch(brandProvider).appName,
        tabs: tabs,
        onTab: _go,
        onNewChat: () => context.push(Routes.newChat),
        onNewGroup: () => context.push(Routes.newGroup),
        onArchived: () => context.push(Routes.archived),
        onAccount: PlatformInfo.isCompanion ? () => showCompanionAccount(context) : null,
        child: body,
      );
    }
    if (profile == ScreenProfile.tablet) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: ResponsiveLayout.showsSplit(context)
                  ? NavigationRailLabelType.all
                  : NavigationRailLabelType.none,
              destinations: [
                for (var i = 0; i < tabs.length; i++)
                  NavigationRailDestination(
                    icon: _BadgeIcon(icon: tabs[i].icon, badge: badges[i]),
                    selectedIcon: _BadgeIcon(
                      icon: tabs[i].activeIcon,
                      badge: badges[i],
                    ),
                    label: Text(tabs[i].label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: child),
          ],
        ),
      );
    }
    final compact = MediaQuery.sizeOf(context).width >= ResponsiveLayout.mobileMax;
    return Scaffold(
      extendBody: true,
      body: child,
      bottomNavigationBar: LiquidTabBar(
        tabs: tabs,
        badges: badges,
        myName: me.bestName,
        myPhotoPath: me.photoPath,
        index: shell.currentIndex,
        onSelect: _go,
        compact: compact,
      ),
    );
  }

  String? _badge(WidgetRef ref, HomeTab tab) {
    final n = switch (tab) {
      HomeTab.chats => ref.watch(totalUnreadProvider),
      HomeTab.calls => ref.watch(missedCallsProvider),
      _ => 0,
    };
    if (n > 0) return n > 99 ? '99+' : '$n';
    if (tab == HomeTab.updates && ref.watch(hasUnviewedStatusProvider)) {
      return '';
    }
    return null;
  }
}

/// Switches tabs with a short fade and settle instead of a hard cut.
/// Inactive tabs keep their state but stop ticking and painting.
class AnimatedBranches extends StatelessWidget {
  const AnimatedBranches({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  // The tab being left is hidden at once (Offstage). Fading it out instead
  // does not work: its ticker is muted when it stops being current, so the
  // fade froze at full opacity and covered tabs with a lower index.
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (var i = 0; i < children.length; i++)
        Offstage(
          offstage: i != index,
          child: TickerMode(
            enabled: i == index,
            child: _BranchFadeIn(active: i == index, child: children[i]),
          ),
        ),
    ],
  );
}

/// Fades and settles a tab in each time it becomes the current one.
class _BranchFadeIn extends StatefulWidget {
  const _BranchFadeIn({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_BranchFadeIn> createState() => _BranchFadeInState();
}

class _BranchFadeInState extends State<_BranchFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );

  @override
  void didUpdateWidget(_BranchFadeIn old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: ScaleTransition(
      scale: Tween(begin: 0.985, end: 1.0).animate(_curve),
      child: widget.child,
    ),
  );
}

/// iOS 27-style liquid glass tab bar. The selected tab sits under a tinted
/// glass droplet that melts into the bar, glides with spring physics, and
/// stretches with its speed. The droplet can be dragged across tabs.
class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({
    super.key,
    required this.tabs,
    required this.badges,
    required this.index,
    required this.onSelect,
    this.myName = '',
    this.myPhotoPath,
    this.compact = false,
  });

  final List<HomeTab> tabs;
  final List<String?> badges;

  /// The "You"/Settings tab shows your profile photo when you have one (WhatsApp).
  final String myName;
  final String? myPhotoPath;
  final int index;
  final ValueChanged<int> onSelect;

  /// Slightly smaller bar on small tablets (600-768 px).
  final bool compact;

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with SingleTickerProviderStateMixin {
  double get _height => widget.compact ? 58.0 : 66.0;
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 30,
  );

  /// Droplet position in tab units (0 = first tab).
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  bool _dragging = false;

  @override
  void didUpdateWidget(LiquidTabBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && !_dragging) {
      _springTo(widget.index.toDouble());
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _springTo(double target) => _pos.animateWith(
    SpringSimulation(_spring, _pos.value, target, _pos.velocity),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom > 0 ? bottom : 12),
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) {
            final tabWidth = box.maxWidth / widget.tabs.length;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {
                _dragging = true;
                _pos.stop();
              },
              onHorizontalDragUpdate: (d) {
                final next = (_pos.value + d.delta.dx / tabWidth).clamp(
                  0.0,
                  widget.tabs.length - 1.0,
                );
                if (next.round() != _pos.value.round()) {
                  HapticFeedback.selectionClick();
                }
                _pos.value = next;
              },
              onHorizontalDragEnd: (d) {
                _dragging = false;
                final fling = d.primaryVelocity ?? 0;
                final target = (_pos.value + fling / tabWidth * 0.12)
                    .round()
                    .clamp(0, widget.tabs.length - 1);
                _springTo(target.toDouble());
                if (target != widget.index) widget.onSelect(target);
              },
              child: LiquidStretch(
                stretch: 0.25,
                interactionScale: 1.02,
                child: LiquidGlassLayer(
                  settings: LiquidGlassSettings.ios27Regular(
                    brightness: brightness,
                  ),
                  child: LiquidGlassBlendGroup(
                    blend: 14,
                    child: AnimatedBuilder(
                      animation: _pos,
                      builder: (context, _) {
                        // Faster movement -> wider, flatter droplet.
                        final speed = (_pos.velocity.abs() / 14).clamp(
                          0.0,
                          1.0,
                        );
                        final dropW = (tabWidth - 10) * (1 + 0.38 * speed);
                        final dropH = (_height - 12) * (1 - 0.14 * speed);
                        final left = (_pos.value + 0.5) * tabWidth - dropW / 2;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: LiquidGlass.grouped(
                                shape: LiquidRoundedSuperellipse(
                                  borderRadius: _height / 2,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Row(
                              children: [
                                for (var i = 0; i < widget.tabs.length; i++)
                                  Expanded(
                                    child: _TabButton(
                                      tab: widget.tabs[i],
                                      iconSize: widget.compact ? 23 : 27,
                                      photo: widget.tabs[i] == HomeTab.you && widget.myPhotoPath != null
                                          ? Avatar(name: widget.myName, photoPath: widget.myPhotoPath, size: 28)
                                          : null,
                                      badge: widget.badges[i],
                                      // Highlight follows the droplet while it moves.
                                      selected: _pos.value.round() == i,
                                      onTap: () => widget.onSelect(i),
                                    ),
                                  ),
                              ],
                            ),
                            // The selected tab sits under a clear glass lens on
                            // top of the icons: it bends and magnifies what is
                            // under it (the icon, the chats behind the bar),
                            // with a bright rim, like a drop of water.
                            Positioned(
                              left: left.clamp(2.0, box.maxWidth - dropW - 2),
                              top: (_height - dropH) / 2,
                              width: dropW,
                              height: dropH,
                              child: IgnorePointer(
                                child: LiquidGlass.withOwnLayer(
                                  settings: LiquidGlassSettings(
                                    refractionHeight: dropH * 0.42,
                                    refractionAmount: 78,
                                    refractionFitsShape: true,
                                    frost: 0,
                                    dispersion: 0.35,
                                    highlight: 0.95,
                                    contourStrength: 0.55,
                                    contourDirectionality: 0.85,
                                    bevelShadowStrength: 0.05,
                                  ),
                                  shape: LiquidRoundedSuperellipse(borderRadius: dropH / 2),
                                  appearance: LiquidGlassAppearance(
                                    tint: scheme.primary.withValues(
                                      alpha: brightness == Brightness.dark ? 0.10 : 0.06,
                                    ),
                                  ),
                                  child: DecoratedBox(
                                    // A faint sheen across the top of the lens.
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(dropH / 2),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.white.withValues(alpha: brightness == Brightness.dark ? 0.10 : 0.22),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                        stops: const [0, 0.55],
                                      ),
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.badge,
    required this.selected,
    required this.onTap,
    this.photo,
    this.iconSize = 27,
  });

  final HomeTab tab;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;
  final Widget? photo;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: 0.72);
    return Semantics(
      selected: selected,
      button: true,
      label: badge == null || badge!.isEmpty
          ? tab.label
          : '${tab.label}, $badge new',
      child: InkResponse(
        onTap: onTap,
        radius: 34,
        highlightShape: BoxShape.circle,
        child: Center(
          child: AnimatedScale(
            scale: selected ? 1.12 : 1,
            duration: const Duration(milliseconds: 420),
            curve: Curves.elasticOut,
            child: photo != null
                ? Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
                    ),
                    child: photo,
                  )
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: _BadgeIcon(
                      key: ValueKey(selected),
                      icon: selected ? tab.activeIcon : tab.icon,
                      badge: badge,
                      color: color,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Desktop sidebar rail: icon above a small label, one column on the far
/// left (Telegram-Desktop style); the "You" tab shows the profile photo.
class _SidebarRail extends StatelessWidget {
  const _SidebarRail({
    required this.tabs,
    required this.badges,
    required this.index,
    required this.onSelect,
    required this.accent,
    required this.onArchived,
    this.onYou,
    this.myName = '',
    this.myPhotoPath,
  });
  final List<HomeTab> tabs;
  final List<String?> badges;
  final int index;
  final ValueChanged<int> onSelect;
  final Color accent;
  final VoidCallback onArchived;
  /// Overrides opening the Settings tab (desktop: the account modal).
  final VoidCallback? onYou;
  final String myName;
  final String? myPhotoPath;

  /// WhatsApp for Mac order: chats, updates, calls on top; then "More".
  static const _primary = [HomeTab.chats, HomeTab.updates, HomeTab.calls];

  @override
  Widget build(BuildContext context) {
    final c = _SidebarColors.of(context);
    final top = [for (final t in _primary) if (tabs.contains(t)) t];
    final more = [for (final t in tabs) if (!top.contains(t) && t != HomeTab.you) t];

    Widget tabItem(HomeTab t) {
      final i = tabs.indexOf(t);
      final badge = badges[i];
      return _SidebarItem(
        icon: index == i ? t.activeIcon : t.icon,
        label: t.label,
        // Chats shows its unread count as plain text on the right.
        trailing: badge != null && badge.isNotEmpty ? badge : null,
        dot: badge != null && badge.isEmpty,
        selected: index == i,
        accent: accent,
        colors: c,
        onTap: () => onSelect(i),
      );
    }

    return Container(
      width: 200,
      color: c.background,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            for (final t in top) tabItem(t),
            const SizedBox(height: 14),
            _SectionLabel(label: 'More', colors: c),
            _SidebarItem(
              icon: Ionicons.archiveOutline,
              label: 'Archived',
              selected: false,
              accent: accent,
              colors: c,
              onTap: onArchived,
            ),
            for (final t in more) tabItem(t),
            const Spacer(),
            if (onYou != null || tabs.contains(HomeTab.you))
              _YouItem(
                name: myName,
                photoPath: myPhotoPath,
                selected: onYou == null && index == tabs.indexOf(HomeTab.you),
                colors: c,
                onTap: onYou ?? () => onSelect(tabs.indexOf(HomeTab.you)),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _SidebarColors {
  const _SidebarColors({
    required this.background,
    required this.text,
    required this.muted,
    required this.hover,
  });
  final Color background;
  final Color text;
  final Color muted;
  final Color hover;

  static _SidebarColors of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark
        ? const _SidebarColors(
            background: Color(0xFF1B1B1B),
            text: Color(0xFFEDEDED),
            muted: Color(0xFF8A8A8A),
            hover: Color(0xFF2A2A2A),
          )
        : const _SidebarColors(
            background: Color(0xFFF2F0ED),
            text: Color(0xFF111B21),
            muted: Color(0xFF667781),
            hover: Color(0xFFE6E3DF),
          );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.colors});
  final String label;
  final _SidebarColors colors;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 16, 4),
        child: Text(
          label,
          style: TextStyle(color: colors.muted, fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      );
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.colors,
    required this.onTap,
    this.trailing,
    this.dot = false,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final _SidebarColors colors;
  final VoidCallback onTap;
  final String? trailing;
  final bool dot;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final fg = widget.selected ? Colors.white : c.text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.selected ? widget.accent : (_hover ? c.hover : null),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 18, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500),
                ),
              ),
              if (widget.trailing != null)
                Text(
                  widget.trailing!,
                  style: TextStyle(
                    color: widget.selected ? Colors.white70 : c.muted,
                    fontSize: 12,
                  ),
                )
              else if (widget.dot)
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: widget.selected ? Colors.white : widget.accent,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _YouItem extends StatelessWidget {
  const _YouItem({
    required this.name,
    required this.photoPath,
    required this.selected,
    required this.colors,
    required this.onTap,
  });
  final String name;
  final String? photoPath;
  final bool selected;
  final _SidebarColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? colors.hover : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Avatar(name: name, photoPath: photoPath, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'You',
                  style: TextStyle(color: colors.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              Icon(Icons.more_horiz_rounded, size: 18, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The native macOS menu bar, WhatsApp for Mac style. Items act on the app
/// (tabs, new chat, new group, archived); the system ones (quit, hide,
/// minimise, zoom, full screen) come from macOS itself.
class _MacMenuBar extends StatelessWidget {
  const _MacMenuBar({
    required this.appName,
    required this.tabs,
    required this.onTab,
    required this.onNewChat,
    required this.onNewGroup,
    required this.onArchived,
    required this.child,
    this.onAccount,
  });
  final VoidCallback? onAccount;
  final String appName;
  final List<HomeTab> tabs;
  final ValueChanged<int> onTab;
  final VoidCallback onNewChat;
  final VoidCallback onNewGroup;
  final VoidCallback onArchived;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    PlatformMenuItem tab(HomeTab t, String label, LogicalKeyboardKey key) {
      final i = tabs.indexOf(t);
      return PlatformMenuItem(
        label: label,
        shortcut: SingleActivator(key, control: true),
        onSelected: i < 0 ? null : () => onTab(i),
      );
    }

    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: appName,
          menus: [
            if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.about))
              const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.about),
            PlatformMenuItemGroup(members: [
              PlatformMenuItem(
                label: onAccount != null ? 'Account…' : 'Settings…',
                shortcut: const SingleActivator(LogicalKeyboardKey.comma, meta: true),
                onSelected: onAccount ??
                    (tabs.contains(HomeTab.you) ? () => onTab(tabs.indexOf(HomeTab.you)) : null),
              ),
            ]),
            const PlatformMenuItemGroup(members: [
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hideOtherApplications),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.showAllApplications),
            ]),
            const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
          ],
        ),
        PlatformMenu(
          label: 'File',
          menus: [
            PlatformMenuItemGroup(members: [
              PlatformMenuItem(
                label: 'New Chat',
                shortcut: const SingleActivator(LogicalKeyboardKey.keyN, meta: true),
                onSelected: onNewChat,
              ),
              PlatformMenuItem(
                label: 'New Group',
                shortcut: const SingleActivator(LogicalKeyboardKey.keyN, meta: true, shift: true),
                onSelected: onNewGroup,
              ),
            ]),
            PlatformMenuItemGroup(members: [
              PlatformMenuItem(
                label: 'New Call…',
                shortcut: const SingleActivator(LogicalKeyboardKey.keyC, meta: true, shift: true),
                onSelected: tabs.contains(HomeTab.calls) ? () => onTab(tabs.indexOf(HomeTab.calls)) : null,
              ),
            ]),
          ],
        ),
        PlatformMenu(
          label: 'View',
          menus: [
            PlatformMenuItemGroup(members: [
              tab(HomeTab.chats, 'Chats', LogicalKeyboardKey.digit1),
              tab(HomeTab.updates, 'Updates', LogicalKeyboardKey.digit2),
              tab(HomeTab.calls, 'Calls', LogicalKeyboardKey.digit3),
              PlatformMenuItem(label: 'Archived', onSelected: onArchived),
              if (onAccount != null)
                PlatformMenuItem(
                  label: 'Profile',
                  shortcut: const SingleActivator(LogicalKeyboardKey.keyP, control: true),
                  onSelected: onAccount,
                )
              else
                tab(HomeTab.you, 'Profile', LogicalKeyboardKey.keyP),
            ]),
            const PlatformMenuItemGroup(members: [
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.toggleFullScreen),
            ]),
          ],
        ),
        const PlatformMenu(
          label: 'Window',
          menus: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.minimizeWindow),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.zoomWindow),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.arrangeWindowsInFront),
          ],
        ),
      ],
      child: child,
    );
  }
}

class _BadgeIcon extends StatelessWidget {
  const _BadgeIcon({
    super.key,
    required this.icon,
    required this.badge,
    this.color,
  });

  static const iconSize = 24.0;

  final IconData icon;
  final String? badge;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final i = Icon(icon, color: color, size: iconSize);
    if (badge == null) return i;
    final scheme = Theme.of(context).colorScheme;
    return Badge(
      backgroundColor: scheme.primary,
      textColor: scheme.onPrimary,
      label: badge!.isEmpty ? null : Text(badge!),
      smallSize: 8,
      child: i,
    );
  }
}
