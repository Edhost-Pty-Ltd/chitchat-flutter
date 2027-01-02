import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/providers/session.dart';
import '../../media/widgets/storage_image.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../../devices/companion_guard.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../providers/status_upload.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../widgets/status_avatar.dart' show kCloseFriendsRing;
import '../widgets/status_privacy_sheet.dart';
import '../widgets/status_video_thumb.dart';
import '../data/status_media_cache.dart';
import 'status_picker_screen.dart';
import '../../../core/widgets/desktop_split.dart';

/// The Updates tab, laid out like WhatsApp: my status, then Recent, Viewed
/// and Hidden updates as expandable sections.
class UpdatesScreen extends ConsumerStatefulWidget {
  const UpdatesScreen({super.key});

  @override
  ConsumerState<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends ConsumerState<UpdatesScreen> {
  String _query = '';
  bool _recentOpen = true;
  bool _viewedOpen = true;
  bool _hiddenOpen = false;

  /// Cards (Facebook-style tall rectangles in a row) instead of the list.
  /// Remembered on this device.
  static const _cardsKey = 'updates_cards_view';
  late bool _cards = ref.read(sharedPrefsProvider).getBool(_cardsKey) ?? false;

  void _toggleView() {
    setState(() => _cards = !_cards);
    ref.read(sharedPrefsProvider).setBool(_cardsKey, _cards);
  }

  Future<void> _more() async {
    final v = await showChoiceSheet<String>(
      context,
      choices: const [
        Choice('privacy', 'Status privacy', icon: Icons.lock_outline_rounded),
        Choice('text', 'Create text status', icon: Icons.edit_outlined),
        Choice('mine', 'My status', icon: Icons.motion_photos_on_outlined),
      ],
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'privacy':
        await showStatusPrivacySheet(context);
      case 'text':
        if (!await blockIfCompanion(context, 'post status updates') && mounted) {
          context.push(Routes.statusComposer);
        }
      case 'mine':
        context.push(Routes.myStatuses);
    }
  }

  @override
  Widget build(BuildContext context) => DesktopSplit(
    list: _buildList(context),
    detail: _UpdatesDetail(
      onText: () async {
        if (!await blockIfCompanion(context, 'post status updates') &&
            context.mounted) {
          context.push(Routes.statusComposer);
        }
      },
    ),
  );

  Widget _buildList(BuildContext context) {
    final mine = ref.watch(myStatusesProvider).value ?? const [];
    final feed = ref.watch(statusFeedProvider);
    final me = ref.watch(meProvider);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    bool matches(StatusGroup g) {
      if (_query.isEmpty) return true;
      final name = ref.read(displayNameProvider(g.ownerId));
      return (name.isEmpty ? (g.latest.ownerName ?? '') : name)
          .toLowerCase()
          .contains(_query);
    }

    return Scaffold(
      backgroundColor: dark
          ? Theme.of(context).scaffoldBackgroundColor
          : Colors.white,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(myStatusesProvider);
            ref.read(viewedStatusesProvider.notifier).refresh();
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: TopButtonsBar(
                  title: 'Updates',
                  leading: [
                    RoundIconButton(
                      icon: Icons.more_horiz_rounded,
                      tooltip: 'More',
                      onPressed: _more,
                    ),
                  ],
                  trailing: [
                    // List or cards: how the updates are laid out.
                    RoundIconButton(
                      icon: _cards
                          ? Icons.view_agenda_outlined
                          : Icons.view_carousel_outlined,
                      tooltip: _cards ? 'Show as a list' : 'Show as cards',
                      onPressed: _toggleView,
                    ),
                    RoundIconButton(
                      icon: Icons.photo_camera_outlined,
                      tooltip: 'Camera',
                      onPressed: () =>
                          pickStatusMedia(context, ImageSource.camera),
                    ),
                    RoundIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'Add status',
                      filled: true,
                      onPressed: () => openStatusPicker(context),
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: LargeTitle('Updates')),
              SliverToBoxAdapter(
                child: SearchPill(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 6, 20, 4),
                  child: Text(
                    'Status',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              ),
              if (_query.isEmpty && !_cards)
                SliverToBoxAdapter(
                  child: InkWell(
                    onTap:
                        mine.isEmpty && ref.watch(statusUploadsProvider).isEmpty
                        ? () => openStatusPicker(context)
                        : () => context.push(Routes.myStatuses),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: mine.isEmpty
                                ? () => openStatusPicker(context)
                                : () =>
                                      context.push(Routes.statusViewer(me.uid)),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                StatusRing(
                                  total: mine.length,
                                  unseen: 0,
                                  ownStatus: true,
                                  child: Avatar(
                                    name: me.bestName,
                                    photoPath: me.photoPath,
                                    size: 52,
                                  ),
                                ),
                                if (mine.isEmpty)
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: dark
                                              ? Theme.of(context)
                                                    .scaffoldBackgroundColor
                                              : Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.add_rounded,
                                        size: 15,
                                        color: scheme.onPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'My status',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Builder(
                                  builder: (context) {
                                    final uploads = ref.watch(
                                      statusUploadsProvider,
                                    );
                                    final active = uploads
                                        .where((u) => !u.failed)
                                        .length;
                                    final failed = uploads.length - active;
                                    if (active > 0 || failed > 0) {
                                      return Text(
                                        active > 0
                                            ? 'Uploading…'
                                            : 'Upload failed · tap to retry',
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: failed > 0 && active == 0
                                              ? scheme.error
                                              : scheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      );
                                    }
                                    return Text(
                                      mine.isEmpty
                                          ? 'Add to my status'
                                          : chatListStamp(mine.last.createdAt),
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          _SmallRound(
                            icon: Icons.photo_camera_outlined,
                            tooltip: 'Photo or video status',
                            onTap: () => openStatusPicker(context),
                          ),
                          const SizedBox(width: 8),
                          _SmallRound(
                            icon: Icons.edit_outlined,
                            tooltip: 'Text status',
                            onTap: () async {
                              if (!await blockIfCompanion(
                                    context,
                                    'post status updates',
                                  ) &&
                                  context.mounted) {
                                context.push(Routes.statusComposer);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ...feed.when(
                loading: () => [
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: CircularProgressIndicator.adaptive(),
                      ),
                    ),
                  ),
                ],
                error: (e, _) => [
                  SliverToBoxAdapter(
                    child: ErrorView(
                      error: e,
                      onRetry: () => ref.invalidate(statusFeedProvider),
                    ),
                  ),
                ],
                data: (f) {
                  final recent = f.recent.where(matches).toList();
                  final viewed = f.viewed.where(matches).toList();
                  final hidden = f.hidden.where(matches).toList();
                  final queue = [
                    ...f.recent,
                    ...f.viewed,
                  ].map((g) => g.ownerId).toList();
                  if (recent.isEmpty &&
                      viewed.isEmpty &&
                      hidden.isEmpty &&
                      !(_cards && _query.isEmpty)) {
                    return [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
                          child: Text(
                            _query.isEmpty
                                ? 'Status updates from your saved contacts appear here.'
                                : 'No updates match "$_query".',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ];
                  }
                  if (_cards) {
                    return [
                      SliverToBoxAdapter(
                        child: _StatusCards(
                          groups: [...recent, ...viewed],
                          queue: queue,
                          showMine: _query.isEmpty,
                        ),
                      ),
                      if (hidden.isNotEmpty)
                        ..._section(
                          'Hidden updates',
                          hidden,
                          _hiddenOpen,
                          () => setState(() => _hiddenOpen = !_hiddenOpen),
                          queue: queue,
                          hidden: true,
                        ),
                    ];
                  }
                  return [
                    if (recent.isNotEmpty)
                      ..._section(
                        'Recent updates',
                        recent,
                        _recentOpen,
                        () => setState(() => _recentOpen = !_recentOpen),
                        queue: queue,
                      ),
                    if (viewed.isNotEmpty)
                      ..._section(
                        'Viewed updates',
                        viewed,
                        _viewedOpen,
                        () => setState(() => _viewedOpen = !_viewedOpen),
                        queue: queue,
                      ),
                    if (hidden.isNotEmpty)
                      ..._section(
                        'Hidden updates',
                        hidden,
                        _hiddenOpen,
                        () => setState(() => _hiddenOpen = !_hiddenOpen),
                        queue: queue,
                        hidden: true,
                      ),
                  ];
                },
              ),
              tabBarClearance,
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _section(
    String title,
    List<StatusGroup> groups,
    bool open,
    VoidCallback toggle, {
    required List<String> queue,
    bool hidden = false,
  }) => [
    SliverToBoxAdapter(
      child: _SectionHeader(
        title: title,
        count: groups.length,
        open: open,
        onTap: toggle,
      ),
    ),
    SliverToBoxAdapter(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: open
            ? Column(
                children: [
                  for (var i = 0; i < groups.length; i++)
                    _StatusRow(
                      group: groups[i],
                      hidden: hidden,
                      queue: queue,
                      showDivider: i < groups.length - 1,
                    ),
                ],
              )
            : const SizedBox(width: double.infinity),
      ),
    ),
  ];
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    required this.open,
    required this.onTap,
  });
  final String title;
  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 8),
        child: Row(
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            const SizedBox(width: 6),
            Text('$count', style: TextStyle(fontSize: 14, color: muted)),
            const Spacer(),
            AnimatedRotation(
              turns: open ? 0 : -0.25,
              duration: const Duration(milliseconds: 220),
              child: Icon(Icons.keyboard_arrow_down_rounded, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallRound extends StatelessWidget {
  const _SmallRound({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              icon,
              size: 20,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pick a photo or a video (up to 1:30) and open the media composer.
Future<void> pickStatusMedia(BuildContext context, ImageSource source) =>
    source == ImageSource.camera
    ? openStatusCamera(context)
    : openStatusPicker(context);

class _StatusRow extends ConsumerWidget {
  const _StatusRow({
    required this.group,
    required this.hidden,
    required this.queue,
    required this.showDivider,
  });

  final StatusGroup group;
  final bool hidden;
  final List<String> queue;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final saved = ref.watch(savedNameProvider(group.ownerId));
    final phone = ref
        .watch(userProfileProvider(group.ownerId))
        .value
        ?.phoneNumber;
    // Not in my phone book: show their number, not the name they chose.
    final shown = (saved != null && saved.isNotEmpty)
        ? saved
        : (phone != null && phone.isNotEmpty)
        ? prettyPhone(phone)
        : (group.latest.ownerName ?? 'Contact');
    final viewed = ref.watch(viewedStatusesProvider);
    final unseen = group.items.where((s) => !viewed.contains(s.id)).length;
    final latest = group.latest;
    return InkWell(
      onTap: () => context.push(
        Routes.statusViewer(group.ownerId),
        extra: hidden ? [group.ownerId] : queue,
      ),
      onLongPress: () => _menu(context, ref, shown),
      child: Opacity(
        opacity: hidden ? 0.6 : 1,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              StatusRing(
                total: group.items.length,
                unseen: unseen,
                closeMask: [for (final s in group.items) s.closeFriends],
                child: _Preview(item: latest, name: shown),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
                  decoration: BoxDecoration(
                    border: showDivider
                        ? Border(
                            bottom: BorderSide(
                              color: theme.dividerColor.withValues(alpha: 0.45),
                              width: 0.5,
                            ),
                          )
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shown,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        chatListStamp(latest.createdAt),
                        style: TextStyle(
                          fontSize: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String name) async {
    final v = await showChoiceSheet<String>(
      context,
      anchor: anchorOf(context),
      choices: [
        const Choice('view', 'View', icon: Icons.play_circle_outline_rounded),
        Choice(
          hidden ? 'show' : 'hide',
          hidden ? 'Show updates' : 'Hide updates',
          icon: hidden
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
        ),
        const Choice(
          'profile',
          'View contact',
          icon: Icons.person_outline_rounded,
        ),
      ],
    );
    if (!context.mounted || v == null) return;
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(statusRepositoryProvider);
    switch (v) {
      case 'view':
        context.push(
          Routes.statusViewer(group.ownerId),
          extra: hidden ? [group.ownerId] : queue,
        );
      case 'hide':
        if (await confirm(
          context,
          title: 'Hide updates',
          message:
              "Stop seeing $name's status updates in Recent updates? They move to Hidden updates.",
          confirmLabel: 'Hide',
        )) {
          await repo.setMuted(uid, group.ownerId, true);
        }
      case 'show':
        await repo.setMuted(uid, group.ownerId, false);
      case 'profile':
        context.push(Routes.user(group.ownerId));
    }
  }
}

/// The cards view: a row of tall rounded rectangles (Facebook stories):
/// Create status, my status, then everyone's latest update, each with
/// their photo in a ring (blue while unseen) and their name.
class _StatusCards extends ConsumerWidget {
  const _StatusCards({
    required this.groups,
    required this.queue,
    required this.showMine,
  });
  final List<StatusGroup> groups;
  final List<String> queue;
  final bool showMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final mine = ref.watch(myStatusesProvider).value ?? const [];
    final uploading = ref.watch(statusUploadsProvider).isNotEmpty;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final h = wide ? 230.0 : 196.0;
    final w = h * 0.6;
    final cards = <Widget>[
      if (showMine)
        _CreateCard(
          width: w,
          name: me.bestName,
          photoPath: me.photoPath,
          // Nothing posted yet: post one. Already posted (or posting): My
          // status, with every update, views and Add status.
          onTap: mine.isEmpty && !uploading
              ? () => openStatusPicker(context)
              : () => context.push(Routes.myStatuses),
        ),
      if (showMine && (mine.isNotEmpty || uploading))
        _Card(
          width: w,
          items: mine,
          name: 'Your status',
          ownerName: me.bestName,
          photoPath: me.photoPath,
          total: mine.length,
          unseen: mine.length,
          busy: uploading,
          onTap: mine.isEmpty
              ? () => context.push(Routes.myStatuses)
              : () => context.push(Routes.statusViewer(me.uid)),
          onLongPress: () => context.push(Routes.myStatuses),
        ),
      for (final g in groups) _GroupCard(group: g, width: w, queue: queue),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: h + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => cards[i],
      ),
    );
  }
}

class _GroupCard extends ConsumerWidget {
  const _GroupCard({
    required this.group,
    required this.width,
    required this.queue,
  });
  final StatusGroup group;
  final double width;
  final List<String> queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedNameProvider(group.ownerId));
    final profile = ref.watch(userProfileProvider(group.ownerId)).value;
    final shown = (saved != null && saved.isNotEmpty)
        ? saved
        : (profile?.phoneNumber?.isNotEmpty ?? false)
        ? prettyPhone(profile!.phoneNumber!)
        : (group.latest.ownerName ?? 'Contact');
    final viewed = ref.watch(viewedStatusesProvider);
    final unseen = group.items.where((s) => !viewed.contains(s.id)).length;
    return _Card(
      width: width,
      items: group.items,
      name: shown,
      ownerName: shown,
      photoPath: profile?.photoPath,
      total: group.items.length,
      unseen: unseen,
      onTap: () =>
          context.push(Routes.statusViewer(group.ownerId), extra: queue),
    );
  }
}

/// One card: a short silent summary of the person's updates. It plays
/// through them (photos and text ~3 s, videos their first seconds, muted),
/// with a bar per update at the top, then starts again.
class _Card extends StatefulWidget {
  const _Card({
    required this.width,
    required this.items,
    required this.name,
    required this.ownerName,
    required this.photoPath,
    required this.total,
    required this.unseen,
    required this.onTap,
    this.onLongPress,
    this.busy = false,
  });
  final double width;
  final List<StatusItem> items;
  final String name;
  final String ownerName;
  final String? photoPath;
  final int total;
  final int unseen;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool busy;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> with SingleTickerProviderStateMixin {
  static const _each = Duration(seconds: 5);
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: _each)
        ..addStatusListener((st) {
          if (st == AnimationStatus.completed &&
              mounted &&
              widget.items.length > 1) {
            setState(() => _i = (_i + 1) % widget.items.length);
            _clock.forward(from: 0);
          }
        });

  /// The update showing: from the oldest to the newest, then again (one
  /// update shows the newest, still).
  int _i = 0;

  @override
  void initState() {
    super.initState();
    if (widget.items.length > 1) _clock.forward();
  }

  @override
  void didUpdateWidget(covariant _Card old) {
    super.didUpdateWidget(old);
    if (_i >= widget.items.length) _i = 0;
    if (widget.items.length > 1 && !_clock.isAnimating) _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seen = widget.unseen == 0;
    final item = widget.items.isEmpty ? null : widget.items[_i];
    final many = widget.items.length > 1;
    return SizedBox(
      width: widget.width,
      child: Material(
        color: Colors.black,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: item != null
                    ? KeyedSubtree(
                        key: ValueKey(item.id),
                        child: _CardPicture(item: item, name: widget.ownerName),
                      )
                    : const ColoredBox(
                        key: ValueKey('none'),
                        color: Color(0xFF1F2937),
                      ),
              ),
              // Shade at the top (the ring) and the bottom (the name).
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x66000000),
                        Color(0x00000000),
                        Color(0x00000000),
                        Color(0xB3000000),
                      ],
                      stops: [0, 0.3, 0.55, 1],
                    ),
                  ),
                ),
              ),
              if (seen)
                const IgnorePointer(
                  child: ColoredBox(color: Color(0x22000000)),
                ),
              // A bar per update: which one is showing, filling as it plays.
              if (many)
                Positioned(
                  left: 6,
                  right: 6,
                  top: 5,
                  child: AnimatedBuilder(
                    animation: _clock,
                    builder: (_, _) => Row(
                      children: [
                        for (var k = 0; k < widget.items.length; k++) ...[
                          if (k > 0) const SizedBox(width: 2),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: k < _i
                                    ? 1
                                    : (k == _i ? _clock.value : 0),
                                minHeight: 2.2,
                                color: Colors.white,
                                backgroundColor: Colors.white30,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              Positioned(
                left: 8,
                top: many ? 13 : 8,
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: seen
                        ? Colors.white54
                        : Theme.of(context).colorScheme.primary,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(1.5),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black,
                    ),
                    child: Avatar(
                      name: widget.ownerName,
                      photoPath: widget.photoPath,
                      size: 32,
                    ),
                  ),
                ),
              ),
              if (widget.busy)
                const Center(
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: Colors.white,
                    ),
                  ),
                ),
              Positioned(
                left: 9,
                right: 9,
                bottom: 9,
                child: Text(
                  widget.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    height: 1.2,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The update itself, filling the card.
class _CardPicture extends StatelessWidget {
  const _CardPicture({required this.item, required this.name});
  final StatusItem item;
  final String name;

  @override
  Widget build(BuildContext context) {
    if (item.isText) {
      return Container(
        color: Color(item.backgroundColor ?? kStatusColours.first.bg),
        padding: const EdgeInsets.fromLTRB(10, 46, 10, 40),
        alignment: Alignment.center,
        child: Text(
          item.text ?? '',
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(item.textColor ?? 0xFFFFFFFF),
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            height: 1.25,
          ),
        ),
      );
    }
    if (item.isVoice) {
      return Container(
        color: Color(item.backgroundColor ?? kStatusColours.first.bg),
        alignment: Alignment.center,
        child: const Icon(Icons.mic_rounded, color: Colors.white, size: 36),
      );
    }
    if (item.isVideo) return _CardVideo(item: item);
    final picture = item.thumbPath ?? item.mediaPath;
    if (picture != null) return StorageImage(picture, fit: BoxFit.cover);
    return Center(child: Avatar(name: name, size: 56));
  }
}

/// A video update playing silently in its card: the first seconds on a
/// loop, from the copy already downloaded (StatusPrefetcher), so it costs no
/// data. Its frame shows until then, or if it is not downloaded yet.
class _CardVideo extends ConsumerStatefulWidget {
  const _CardVideo({required this.item});
  final StatusItem item;
  @override
  ConsumerState<_CardVideo> createState() => _CardVideoState();
}

class _CardVideoState extends ConsumerState<_CardVideo> {
  static const _clip = Duration(seconds: 3);
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final path = widget.item.mediaPath;
    if (path == null || kIsWeb) return;
    final file = await ref.read(statusMediaCacheProvider).cached(path);
    if (file == null || !mounted) return;
    final c = VideoPlayerController.file(
      file,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    try {
      await c.initialize();
      await c.setVolume(0);
      if (!mounted) {
        await c.dispose();
        return;
      }
      c.addListener(() {
        if (c.value.position >= _clip) c.seekTo(Duration.zero);
      });
      await c.setLooping(true);
      await c.play();
      setState(() => _c = c);
    } catch (_) {
      await c.dispose();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Stack(
      fit: StackFit.expand,
      children: [
        StatusVideoThumb(item: widget.item),
        if (c != null && c.value.isInitialized)
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: c.value.size.width,
              height: c.value.size.height,
              child: VideoPlayer(c),
            ),
          )
        else
          const Center(
            child: Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white70,
              size: 34,
            ),
          ),
      ],
    );
  }
}

/// First card: my photo on top, a "+" and "Create status" below.
class _CreateCard extends StatelessWidget {
  const _CreateCard({
    required this.width,
    required this.name,
    required this.photoPath,
    required this.onTap,
  });
  final double width;
  final String name;
  final String? photoPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final surface = dark ? const Color(0xFF1C2230) : Colors.white;
    return SizedBox(
      width: width,
      child: Material(
        // The shape carries the corners (Material asserts if borderRadius is
        // given as well).
        color: surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.6),
            width: 0.6,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) {
              final top = box.maxHeight * 0.66;
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: top,
                    child: photoPath != null
                        ? StorageImage(photoPath!, fit: BoxFit.cover)
                        : ColoredBox(
                            color: scheme.primary.withValues(alpha: 0.15),
                            child: Center(child: Avatar(name: name, size: 56)),
                          ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: top - 20,
                    child: Center(
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: surface, width: 3.5),
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          color: scheme.onPrimary,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 6,
                    right: 6,
                    bottom: 12,
                    child: Text(
                      'Create status',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// WhatsApp status ring: one arc per update, brand colour for unseen ones,
/// grey for seen. My own ring is brand-coloured when I have updates.
class StatusRing extends StatelessWidget {
  const StatusRing({
    super.key,
    required this.total,
    required this.unseen,
    required this.child,
    this.ownStatus = false,
    this.closeMask,
  });
  final int total;
  final int unseen;
  final bool ownStatus;

  /// Per update (oldest first): shared with Close friends. Those segments
  /// are green while unseen.
  final List<bool>? closeMask;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      foregroundPainter: total == 0
          ? null
          : _RingPainter(
              total: total,
              unseen: ownStatus ? total : unseen,
              seenColor: scheme.onSurfaceVariant.withValues(alpha: 0.35),
              unseenColor: scheme.primary,
              closeMask: closeMask,
            ),
      child: Padding(padding: const EdgeInsets.all(4), child: child),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.total,
    required this.unseen,
    required this.seenColor,
    required this.unseenColor,
    this.closeMask,
  });
  final int total;
  final int unseen;
  final Color seenColor;
  final Color unseenColor;
  final List<bool>? closeMask;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(1.25, 1.25, size.width - 2.5, size.height - 2.5);
    const full = 2 * 3.141592653589793;
    final gap = total == 1 ? 0.0 : 0.14;
    final sweep = full / total - gap;
    final seenCount = total - unseen;
    for (var i = 0; i < total; i++) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = i < seenCount
            ? seenColor
            : (closeMask != null && i < closeMask!.length && closeMask![i] ? kCloseFriendsRing : unseenColor);
      canvas.drawArc(
        rect,
        -full / 4 + i * (sweep + gap) + gap / 2,
        sweep,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.total != total ||
      old.unseen != unseen ||
      old.unseenColor != unseenColor ||
      old.closeMask?.join() != closeMask?.join();
}

class _Preview extends StatelessWidget {
  const _Preview({required this.item, required this.name});

  final StatusItem item;
  final String name;

  @override
  Widget build(BuildContext context) {
    const size = 46.0;
    if (item.isText) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: Color(item.backgroundColor ?? kStatusColours.first.bg),
        child: Text(
          (item.text ?? '').characters.take(2).toString(),
          style: TextStyle(
            color: Color(item.textColor ?? 0xFFFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    // The small thumbnail when there is one (photos posted since it was
    // added); the full photo otherwise.
    final picture =
        item.thumbPath ??
        (item.type == StatusType.image ? item.mediaPath : null);
    if (item.type == StatusType.image && picture != null) {
      return ClipOval(
        child: StorageImage(picture, width: size, height: size),
      );
    }
    // Videos: a frame of the video (WhatsApp), never the profile photo.
    if (item.isVideo) {
      return ClipOval(
        child: StatusVideoThumb(item: item, width: size, height: size),
      );
    }
    if (item.isVoice) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: Color(item.backgroundColor ?? kStatusColours.first.bg),
        child: const Icon(Icons.mic_rounded, color: Colors.white),
      );
    }
    return Stack(
      children: [
        Avatar(name: name, size: size),
        const Positioned(
          right: 0,
          bottom: 0,
          child: Icon(Icons.play_circle_fill, size: 18),
        ),
      ],
    );
  }
}

/// Desktop: "My status" beside the updates list (WhatsApp for Mac).
class _UpdatesDetail extends ConsumerWidget {
  const _UpdatesDetail({required this.onText});
  final VoidCallback onText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final mine = ref.watch(myStatusesProvider).value ?? const [];
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final card = dark ? const Color(0xFF262626) : Colors.white;
    final muted = theme.colorScheme.onSurfaceVariant;
    final accent = theme.colorScheme.primary;
    Widget roundButton(IconData icon, String tip, VoidCallback onTap) =>
        Tooltip(
          message: tip,
          child: Material(
            color: dark ? const Color(0xFF353535) : const Color(0xFFEDEBE8),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(icon, size: 17),
              ),
            ),
          ),
        );
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: Center(
            child: Text(
              'My status',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              color: card,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => mine.isEmpty
                    ? openStatusPicker(context)
                    : context.push(Routes.myStatuses),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Avatar(
                            name: me.bestName,
                            photoPath: me.photoPath,
                            size: 40,
                          ),
                          if (mine.isEmpty)
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: card, width: 2),
                                ),
                                child: const Icon(
                                  Icons.add,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'My status',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              mine.isEmpty
                                  ? 'Add to my status'
                                  : (mine.length == 1
                                        ? '1 update'
                                        : '${mine.length} updates'),
                              style: TextStyle(color: muted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      roundButton(
                        Icons.photo_camera_outlined,
                        'Camera',
                        () => pickStatusMedia(context, ImageSource.camera),
                      ),
                      const SizedBox(width: 8),
                      roundButton(Icons.edit_outlined, 'Text status', onText),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          'Your status updates disappear after 24 hours.',
          style: TextStyle(color: muted, fontSize: 11.5),
        ),
        const Spacer(),
      ],
    );
  }
}
