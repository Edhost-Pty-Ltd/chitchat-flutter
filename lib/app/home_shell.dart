import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../core/widgets/avatar.dart';
import '../core/widgets/responsive_layout.dart';
import '../features/auth/providers/session.dart';
import '../features/calls/data/call_repository.dart';
import '../features/chats/providers/chat_providers.dart';
import '../features/status/data/status_repository.dart';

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
      // Desktop / macOS: navigation sits in a left sidebar rail with labels,
      // content fills the window (chat detail panes are inside the branches).
      return Scaffold(
        body: Row(
          children: [
            _SidebarRail(
              tabs: tabs,
              badges: badges,
              index: shell.currentIndex,
              onSelect: _go,
              myName: me.bestName,
              myPhotoPath: me.photoPath,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: child),
          ],
        ),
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
                            Positioned(
                              left: left.clamp(2.0, box.maxWidth - dropW - 2),
                              top: (_height - dropH) / 2,
                              width: dropW,
                              height: dropH,
                              child: LiquidGlass.grouped(
                                shape: LiquidRoundedSuperellipse(
                                  borderRadius: dropH / 2,
                                ),
                                appearance: LiquidGlassAppearance(
                                  tint: scheme.primary.withValues(
                                    alpha: brightness == Brightness.dark
                                        ? 0.32
                                        : 0.16,
                                  ),
                                ),
                                // A solid pill under the selected tab (WhatsApp),
                                // so it shows even where the glass is faint.
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(dropH / 2),
                                    color: brightness == Brightness.dark
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : Color.alphaBlend(
                                            scheme.primary.withValues(alpha: 0.10),
                                            const Color(0xFFE9EBEE),
                                          ),
                                  ),
                                  child: const SizedBox.expand(),
                                ),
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
    this.myName = '',
    this.myPhotoPath,
  });

  final List<HomeTab> tabs;
  final List<String?> badges;
  final int index;
  final ValueChanged<int> onSelect;
  final String myName;
  final String? myPhotoPath;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF10151F)
          : scheme.surface,
      child: SizedBox(
        width: 96,
        child: SafeArea(
          right: false,
          child: Column(children: [
            const SizedBox(height: 12),
            for (var i = 0; i < tabs.length; i++)
              _SidebarButton(
                tab: tabs[i],
                badge: badges[i],
                selected: index == i,
                photo: tabs[i] == HomeTab.you && myPhotoPath != null
                    ? Avatar(name: myName, photoPath: myPhotoPath, size: 28)
                    : null,
                onTap: () => onSelect(i),
              ),
            const Spacer(),
          ]),
        ),
      ),
    );
  }
}

class _SidebarButton extends StatelessWidget {
  const _SidebarButton({
    required this.tab,
    required this.badge,
    required this.selected,
    required this.onTap,
    this.photo,
  });

  final HomeTab tab;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;
  final Widget? photo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: 76,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? scheme.primary.withValues(alpha: 0.10) : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              photo ??
                  _BadgeIcon(
                    icon: selected ? tab.activeIcon : tab.icon,
                    badge: badge,
                    color: colour,
                  ),
              const SizedBox(height: 4),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colour, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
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
