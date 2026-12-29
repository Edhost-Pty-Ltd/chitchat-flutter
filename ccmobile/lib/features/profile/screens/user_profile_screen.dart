import '../../safety/chat_safety_banner.dart';
import '../../personalisation/domain/profile_look.dart';
import '../../personalisation/widgets/profile_avatar_stage.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../../status/widgets/status_avatar.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/business_hours.dart';
import '../../business/domain/industries.dart';
import '../../business/screens/business_catalog_screen.dart';
import '../../calls/providers/call_controller.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/data/presence_service.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_providers.dart';
import '../../chats/screens/chats_screen.dart' show pickMuteDuration;
import '../../chats/domain/disappearing.dart' show disappearLabel;
import '../../chats/widgets/disappearing_sheet.dart';
import '../../chats/widgets/report_sheet.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../media/widgets/storage_image.dart';
import '../data/profile_repository.dart';
import '../domain/user_profile.dart';
import '../providers/display_name.dart';

/// `d_<uidA>_<uidB>` with the uids sorted (functions directChatId).
String directChatIdFor(String a, String b) {
  final ids = [a, b]..sort();
  return 'd_${ids.join('_')}';
}

/// Groups both of us are in, from my inbox (chat docs are read one by one
/// because the chats rule does not allow list queries).
final _groupsInCommonProvider = FutureProvider.autoDispose
    .family<List<ChatInfo>, String>((ref, otherUid) async {
      final inbox = await ref.watch(inboxProvider.future);
      final repo = ref.read(chatRepositoryProvider);
      final groups = inbox.where((e) => e.isGroup && !e.removed).take(100);
      final infos = await Future.wait(
        groups.map((e) => repo.getChat(e.chatId).catchError((_) => null)),
      );
      return infos
          .whereType<ChatInfo>()
          .where((c) => c.members.contains(otherUid))
          .toList();
    });

// ─── Entry point ─────────────────────────────────────────────────────────────

class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({super.key, required this.uid});
  final String uid;
  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  @override
  void initState() {
    super.initState();
    ref.read(profileRepositoryProvider).recordProfileView(widget.uid);
    ref
        .read(profileRepositoryProvider)
        .refreshIfOlder(widget.uid, const Duration(minutes: 5))
        .then((fresh) {
          if (fresh && mounted) ref.invalidate(userProfileProvider(widget.uid));
        });
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider(widget.uid));
    return AsyncValueView(
      value: profile,
      onRetry: () => ref.invalidate(userProfileProvider(widget.uid)),
      isEmpty: (p) => p == null,
      empty: Scaffold(
        appBar: AppBar(title: const Text('Contact info')),
        body: const EmptyState(
          icon: Icons.person_off_outlined,
          title: 'This account no longer exists',
        ),
      ),
      data: (p) => p!.isBusiness
          ? _BusinessProfilePage(profile: p)
          : _PersonalProfilePage(profile: p),
    );
  }
}

// ─── Business profile ────────────────────────────────────────────────────────

class _BusinessProfilePage extends ConsumerStatefulWidget {
  const _BusinessProfilePage({required this.profile});
  final UserProfile profile;
  @override
  ConsumerState<_BusinessProfilePage> createState() =>
      _BusinessProfilePageState();
}

class _BusinessProfilePageState extends ConsumerState<_BusinessProfilePage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final me = ref.watch(currentUidProvider)!;
    final name = ref.watch(displayNameProvider(p.uid));
    final blocked = ref.watch(blockedIdsProvider).contains(p.uid);
    final chatId = directChatIdFor(me, p.uid);
    final inbox = ref.watch(inboxEntryProvider(chatId)).value;
    final b = p.business;
    // Anyone can browse and buy from a business, whichever app they use
    // (only business accounts can add items: firestore.rules catalogItems).
    final catalog = ref.watch(catalogProvider(p.uid)).value ?? const <CatalogItem>[];
    final visibleCatalog = catalog.where((i) => i.available).toList();
    final common = ref.watch(_groupsInCommonProvider(p.uid)).value ?? const [];

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final surface = dark ? const Color(0xFF1C1C1E) : Colors.white;
    final dividerCol = dark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA);

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          // ── App bar ──
          SliverAppBar(
            pinned: true,
            expandedHeight: 0,
            backgroundColor: dark ? const Color(0xFF1C1C1E) : Colors.white,
            leading: IconButton(
              icon: const Icon(Ionicons.chevronBack),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(name.isEmpty ? 'Business info' : name),
            centerTitle: true,
            actions: [
              if (me == p.uid)
                TextButton(
                  onPressed: () => context.push(Routes.editProfile),
                  child: const Text('Edit'),
                ),
              const SizedBox(width: 8),
            ],
          ),

          // ── Cover + avatar + name ──
          SliverToBoxAdapter(
            child: _BusinessHero(profile: p, name: name),
          ),

          // ── Action buttons ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _ActionButton(
                      icon: Ionicons.callOutline,
                      label: 'Audio',
                      onTap: blocked
                          ? null
                          : () => ref
                                .read(callControllerProvider.notifier)
                                .startCall(context, p.uid, video: false),
                    ),
                    if (visibleCatalog.isNotEmpty)
                      _ActionButton(
                        icon: Ionicons.storefrontOutline,
                        label: 'Catalog',
                        onTap: () => _openCatalog(context, p, visibleCatalog),
                      ),
                    _ActionButton(
                      icon: Ionicons.shareSocialOutline,
                      label: 'Share',
                      onTap: () => _share(context, p),
                    ),
                    _ActionButton(
                      icon: Ionicons.searchOutline,
                      label: 'Search',
                      onTap: () => _search(context, chatId),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Catalog preview ──
          if (visibleCatalog.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                child: Row(
                  children: [
                    Text(
                      'Catalog',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _openCatalog(context, p, visibleCatalog),
                      icon: const Text('See all'),
                      label: const Icon(Ionicons.chevronForward, size: 16),
                      style: TextButton.styleFrom(
                        foregroundColor: primary,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _CatalogPreviewGrid(
                    items: visibleCatalog.take(6).toList(),
                    onSeeAll: () => _openCatalog(context, p, visibleCatalog),
                  ),
                ),
              ),
            ),
          ],

          // ── Business details card ──
          if (b != null) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      // Hours
                      if (hasSchedule(b.workSchedule))
                        _BusinessHoursRow(
                          business: b,
                          dividerColor: dividerCol,
                        ),

                      // Industry
                      if (industryLabel(b.industry) != null)
                        _InfoRow(
                          icon: Ionicons.briefcaseOutline,
                          text: industryLabel(b.industry)!,
                          divider: dividerCol,
                          showDivider:
                              p.about?.isNotEmpty == true ||
                              b.email != null ||
                              b.website != null ||
                              b.address != null,
                        ),

                      // About / description
                      if (p.about?.isNotEmpty == true)
                        _InfoRow(
                          icon: Ionicons.documentTextOutline,
                          text: p.about!,
                          divider: dividerCol,
                          showDivider:
                              b.email != null ||
                              b.website != null ||
                              b.address != null,
                          maxLines: 4,
                        ),

                      // Email
                      if (b.email?.isNotEmpty == true)
                        _InfoRow(
                          icon: Ionicons.mailOutline,
                          text: b.email!,
                          divider: dividerCol,
                          showDivider: b.website != null || b.address != null,
                          onTap: () =>
                              launchUrl(Uri(scheme: 'mailto', path: b.email)),
                          accent: true,
                        ),

                      // Website
                      if (b.website?.isNotEmpty == true)
                        _InfoRow(
                          icon: Ionicons.globeOutline,
                          text: b.website!,
                          divider: dividerCol,
                          showDivider: b.address != null,
                          onTap: () => launchUrl(
                            Uri.parse(
                              b.website!.startsWith('http')
                                  ? b.website!
                                  : 'https://${b.website}',
                            ),
                            mode: LaunchMode.externalApplication,
                          ),
                          accent: true,
                        ),

                      // Address
                      if (b.address != null && !b.address!.isEmpty)
                        _InfoRow(
                          icon: Ionicons.locationOutline,
                          text: b.address!.oneLine,
                          divider: dividerCol,
                          showDivider: false,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          // ── Business account badge ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: _NavRow(
                  icon: Ionicons.informationCircleOutline,
                  title: 'Business account',
                  subtitle: 'This is a ChitChat Business account',
                  divider: dividerCol,
                  showDivider: false,
                  onTap: null,
                ),
              ),
            ),
          ),

          // ── Chat settings group ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    _NavRow(
                      icon: Ionicons.imagesOutline,
                      title: 'Media, links and docs',
                      trailing: inbox == null ? '' : null,
                      divider: dividerCol,
                      showDivider: true,
                      onTap: inbox == null
                          ? null
                          : () => context.push(Routes.chatMedia(chatId)),
                    ),
                    if (inbox != null)
                      _NavRow(
                        icon: Ionicons.starOutline,
                        title: 'Starred messages',
                        divider: dividerCol,
                        showDivider: true,
                        onTap: () => context.push(Routes.starredIn(chatId)),
                      ),
                    if (inbox != null)
                      _DisappearingNavRow(chatId: chatId, divider: dividerCol),
                    if (inbox != null)
                      _NavRow(
                        icon: inbox.isMuted
                            ? Ionicons.notificationsOffOutline
                            : Ionicons.notificationsOutline,
                        title: 'Notifications',
                        trailing: inbox.isMuted ? 'Muted' : 'On',
                        divider: dividerCol,
                        showDivider: false,
                        onTap: () =>
                            _toggleMute(context, ref, chatId, inbox.isMuted),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // ── Groups in common ──
          if (common.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '${common.length} group${common.length == 1 ? '' : 's'} in common',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < common.length; i++)
                        Column(
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 2,
                              ),
                              leading: Avatar(
                                name: common[i].groupName ?? 'Group',
                                photoPath: common[i].groupPhotoPath,
                                size: 42,
                                isGroup: true,
                              ),
                              title: Text(
                                common[i].groupName ?? 'Group',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${common[i].members.length} members',
                                style: theme.textTheme.bodySmall,
                              ),
                              trailing: const Icon(
                                Ionicons.chevronForward,
                                size: 16,
                              ),
                              onTap: () =>
                                  context.push(Routes.chat(common[i].id)),
                            ),
                            if (i < common.length - 1)
                              Divider(height: 1, indent: 74, color: dividerCol),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          // ── Destructive actions ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        if (inbox != null) ...[
                          _DestructiveRow(
                            icon: Ionicons.trashOutline,
                            label: 'Clear chat',
                            color: AppColors.danger,
                            onTap: () => _clearChat(context, ref, chatId),
                            showDivider: true,
                            divider: dividerCol,
                          ),
                        ],
                        _DestructiveRow(
                          icon: blocked
                              ? Ionicons.checkmarkCircleOutline
                              : Ionicons.banOutline,
                          label: blocked
                              ? 'Unblock ${name.isNotEmpty ? name : 'this business'}'
                              : 'Block business',
                          color: blocked ? primary : AppColors.danger,
                          onTap: () =>
                              _toggleBlock(context, ref, blocked, name),
                          showDivider: true,
                          divider: dividerCol,
                        ),
                        _DestructiveRow(
                          icon: Ionicons.flagOutline,
                          label: 'Report business',
                          color: AppColors.danger,
                          onTap: () => showReportSheet(
                            context,
                            ref,
                            reportedId: p.uid,
                            chatId: inbox != null ? chatId : null,
                          ),
                          showDivider: false,
                          divider: dividerCol,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openCatalog(
    BuildContext context,
    UserProfile p,
    List<CatalogItem> items,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BusinessCatalogScreen(ownerUid: p.uid, ownerProfile: p),
      ),
    );
  }

  /// Share the contact (name and number) through the system share sheet.
  Future<void> _share(BuildContext context, UserProfile p) async {
    final lines = [
      p.bestName,
      if (p.phoneNumber != null && p.phoneNumber != p.bestName) p.phoneNumber!,
      if (p.isBusiness) 'on ChitChat Business' else 'on ChitChat',
    ];
    await SharePlus.instance.share(ShareParams(text: lines.join('\n'), subject: p.bestName));
  }

  void _search(BuildContext context, String chatId) {
    // Navigate to chat with search open.
    context.push(Routes.chat(chatId));
  }

  Future<void> _toggleMute(
    BuildContext context,
    WidgetRef ref,
    String chatId,
    bool muted,
  ) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    if (muted) return repo.setMuted(uid, chatId, null);
    final d = await pickMuteDuration(context);
    if (d != null) await repo.setMuted(uid, chatId, d);
  }

  Future<void> _clearChat(
    BuildContext context,
    WidgetRef ref,
    String chatId,
  ) async {
    final ok = await confirm(
      context,
      title: 'Clear chat?',
      message: 'This removes the messages from your phone only.',
      confirmLabel: 'Clear chat',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(
      context,
      () => ref
          .read(chatRepositoryProvider)
          .clearChat(ref.read(currentUidProvider)!, chatId),
    );
  }

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref,
    bool blocked,
    String name,
  ) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(profileRepositoryProvider);
    final p = widget.profile;
    if (blocked) {
      await runWithProgress(context, () => repo.unblock(uid, p.uid));
      if (context.mounted) {
        showSnack(
          context,
          '${name.isNotEmpty ? name : 'Business'} has been unblocked.',
        );
      }
      return;
    }
    final ok = await confirm(
      context,
      title: 'Block ${name.isNotEmpty ? name : 'this business'}?',
      message: "They won't be able to message or call you.",
      confirmLabel: 'Block',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(context, () => repo.block(uid, p));
  }
}

// ─── Personal profile ─────────────────────────────────────────────────────────

class _PersonalProfilePage extends ConsumerWidget {
  const _PersonalProfilePage({required this.profile});
  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider)!;
    final brand = ref.watch(brandProvider);
    final name = ref.watch(displayNameProvider(profile.uid));
    final saved = ref.watch(savedNameProvider(profile.uid));
    final presence =
        ref.watch(presenceProvider(profile.uid)).value ?? Presence.unknown;
    final blocked = ref.watch(blockedIdsProvider).contains(profile.uid);
    final chatId = directChatIdFor(me, profile.uid);
    final inbox = ref.watch(inboxEntryProvider(chatId)).value;
    final common =
        ref.watch(_groupsInCommonProvider(profile.uid)).value ?? const [];

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF1C1C1E) : Colors.white;
    final dividerCol = dark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA);
    final primary = theme.colorScheme.primary;

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7),
      appBar: AppBar(
        backgroundColor: dark ? const Color(0xFF1C1C1E) : Colors.white,
        leading: IconButton(
          icon: const Icon(Ionicons.chevronBack),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Contact info'),
        centerTitle: true,
        actions: [
          if (me != profile.uid && profile.phoneNumber != null)
            TextButton(
              onPressed: () => _editContact(
                context,
                ref,
                saved != null,
                name.isEmpty ? '' : name,
              ),
              child: const Text('Edit'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Header
          Container(
            color: profile.look.theme == null ? surface : null,
            decoration: profile.look.theme == null ? null : BoxDecoration(gradient: profile.look.theme!.gradient),
            padding: const EdgeInsets.fromLTRB(0, 24, 0, 20),
            child: Column(
              children: [
                // Unseen statuses: blue ring, tap plays them; otherwise
                // tap shows the photo full screen (drag down to close).
                ProfileAvatarStage(
                  look: profile.photoPath == null ? ProfileLook(effect: profile.look.effect, themeId: profile.look.themeId) : profile.look,
                  size: 100,
                  photoSize: ref.watch(hasUnseenStatusProvider(profile.uid)) ? 100 - 2 * 4.4 : 100,
                  child: StatusAvatar(
                    uid: profile.uid,
                    name: name.isEmpty ? prettyPhone(profile.phoneNumber) : name,
                    photoPath: profile.photoPath,
                    size: 100,
                    heroTag: 'avatar-${profile.uid}',
                  ),
                ),
                const SizedBox(height: 12),
                NameWithBadge(
                  name: name.isEmpty ? prettyPhone(profile.phoneNumber) : name,
                  verified: profile.verifiedBusiness,
                  badgeSize: 22,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: profile.look.theme == null ? null : Colors.white,
                  ),
                ),
                if (profile.phoneNumber != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    prettyPhone(profile.phoneNumber),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  presence.online
                      ? 'Online'
                      : (presence.hidden
                            ? ''
                            : lastSeenLabel(presence.lastSeen)),
                  style: TextStyle(
                    fontSize: 13,
                    color: presence.online
                        ? AppColors.success
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _ActionButton(
                      icon: Ionicons.chatbubbleOutline,
                      label: 'Message',
                      onTap: () => _openChat(context, ref),
                    ),
                    if (brand.features.voiceCalls)
                      _ActionButton(
                        icon: Ionicons.callOutline,
                        label: 'Audio',
                        onTap: blocked
                            ? null
                            : () => ref
                                  .read(callControllerProvider.notifier)
                                  .startCall(
                                    context,
                                    profile.uid,
                                    video: false,
                                  ),
                      ),
                    if (brand.features.videoCalls)
                      _ActionButton(
                        icon: Ionicons.videocamOutline,
                        label: 'Video',
                        onTap: blocked
                            ? null
                            : () => ref
                                  .read(callControllerProvider.notifier)
                                  .startCall(context, profile.uid, video: true),
                      ),
                    _ActionButton(
                      icon: Ionicons.searchOutline,
                      label: 'Search',
                      onTap: () => context.push(Routes.chat(chatId)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (saved == null && profile.phoneNumber != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  leading: Icon(Ionicons.personAddOutline, color: primary),
                  title: Text(
                    'Add to contacts',
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => _saveContact(context, ref, name),
                ),
              ),
            ),
          ],

          if (profile.about?.isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  leading: Icon(
                    Ionicons.documentTextOutline,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  title: const Text(
                    'About',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(profile.about!),
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  _NavRow(
                    icon: Ionicons.imagesOutline,
                    title: 'Media, links and docs',
                    divider: dividerCol,
                    showDivider: inbox != null,
                    onTap: inbox == null
                        ? null
                        : () => context.push(Routes.chatMedia(chatId)),
                  ),
                  if (inbox != null)
                    _NavRow(
                      icon: Ionicons.starOutline,
                      title: 'Starred messages',
                      divider: dividerCol,
                      showDivider: true,
                      onTap: () => context.push(Routes.starredIn(chatId)),
                    ),
                  if (inbox != null)
                    _DisappearingNavRow(chatId: chatId, divider: dividerCol),
                  if (inbox != null)
                    _NavRow(
                      icon: inbox.isMuted
                          ? Ionicons.notificationsOffOutline
                          : Ionicons.notificationsOutline,
                      title: 'Notifications',
                      trailing: inbox.isMuted ? 'Muted' : 'On',
                      divider: dividerCol,
                      showDivider: false,
                      onTap: () =>
                          _toggleMute(context, ref, chatId, inbox.isMuted),
                    ),
                ],
              ),
            ),
          ),

          if (common.isNotEmpty) ...[
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${common.length} group${common.length == 1 ? '' : 's'} in common',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < common.length; i++)
                      Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 2,
                            ),
                            leading: Avatar(
                              name: common[i].groupName ?? 'Group',
                              photoPath: common[i].groupPhotoPath,
                              size: 42,
                              isGroup: true,
                            ),
                            title: Text(
                              common[i].groupName ?? 'Group',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${common[i].members.length} members',
                            ),
                            trailing: const Icon(
                              Ionicons.chevronForward,
                              size: 16,
                            ),
                            onTap: () =>
                                context.push(Routes.chat(common[i].id)),
                          ),
                          if (i < common.length - 1)
                            Divider(height: 1, indent: 74, color: dividerCol),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
            child: Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  if (inbox != null)
                    _DestructiveRow(
                      icon: Ionicons.trashOutline,
                      label: 'Clear chat',
                      color: AppColors.danger,
                      onTap: () => _clearChat(context, ref, chatId),
                      showDivider: true,
                      divider: dividerCol,
                    ),
                  _DestructiveRow(
                    icon: blocked
                        ? Ionicons.checkmarkCircleOutline
                        : Ionicons.banOutline,
                    label: blocked ? 'Unblock $name' : 'Block $name',
                    color: blocked ? primary : AppColors.danger,
                    onTap: () => _toggleBlock(context, ref, blocked, name),
                    showDivider: true,
                    divider: dividerCol,
                  ),
                  _DestructiveRow(
                    icon: Ionicons.flagOutline,
                    label: 'Report $name',
                    color: AppColors.danger,
                    onTap: () => showReportSheet(
                      context,
                      ref,
                      reportedId: profile.uid,
                      chatId: inbox != null ? chatId : null,
                    ),
                    showDivider: false,
                    divider: dividerCol,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openChat(BuildContext context, WidgetRef ref) async {
    final router = GoRouter.of(context);
    final id = await runWithProgress(
      context,
      () => ref.read(chatRepositoryProvider).openDirectChat(profile.uid),
      label: 'Opening chat...',
    );
    if (id != null) router.push(Routes.chat(id));
  }

  /// Edit the name in the phone's contacts app. A person who is not saved yet
  /// opens the new-contact form with their number filled in.
  Future<void> _editContact(
    BuildContext context,
    WidgetRef ref,
    bool isSaved,
    String name,
  ) async {
    try {
      final phone = profile.phoneNumber!;
      String? contactId;
      if (isSaved) {
        // Compare the last 9 digits so "082…" and "+2782…" match.
        String tail(String n) {
          final d = n.replaceAll(RegExp(r'\D'), '');
          return d.length > 9 ? d.substring(d.length - 9) : d;
        }
        final target = tail(phone);
        final all = await FlutterContacts.getAll(
          properties: {ContactProperty.phone},
        );
        for (final c in all) {
          if (c.phones.any((p) => tail(p.number) == target)) {
            contactId = c.id;
            break;
          }
        }
      }
      if (contactId != null) {
        await FlutterContacts.native.showEditor(contactId);
      } else {
        await FlutterContacts.native.showCreator(
          contact: Contact(phones: [Phone(number: phone)]),
        );
      }
      await ref.read(contactsProvider.notifier).refresh();
    } catch (_) {
      if (context.mounted) {
        showSnack(context, 'Could not open the contacts app.', error: true);
      }
    }
  }

  Future<void> _saveContact(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    try {
      await FlutterContacts.native.showCreator(
        contact: Contact(
          name: Name(first: name),
          phones: [Phone(number: profile.phoneNumber!)],
        ),
      );
      await ref.read(contactsProvider.notifier).refresh();
    } catch (_) {
      if (context.mounted) {
        showSnack(context, 'Could not open the contacts app.', error: true);
      }
    }
  }

  Future<void> _toggleMute(
    BuildContext context,
    WidgetRef ref,
    String chatId,
    bool muted,
  ) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(chatRepositoryProvider);
    if (muted) return repo.setMuted(uid, chatId, null);
    final d = await pickMuteDuration(context);
    if (d != null) await repo.setMuted(uid, chatId, d);
  }

  Future<void> _clearChat(
    BuildContext context,
    WidgetRef ref,
    String chatId,
  ) async {
    final ok = await confirm(
      context,
      title: 'Clear chat?',
      message: 'This removes the messages from your phone only.',
      confirmLabel: 'Clear chat',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(
      context,
      () => ref
          .read(chatRepositoryProvider)
          .clearChat(ref.read(currentUidProvider)!, chatId),
    );
  }

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref,
    bool blocked,
    String name,
  ) async {
    final uid = ref.read(currentUidProvider)!;
    final repo = ref.read(profileRepositoryProvider);
    if (blocked) {
      await runWithProgress(context, () => repo.unblock(uid, profile.uid));
      if (context.mounted) showSnack(context, '$name has been unblocked.');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Block $name?',
      message: "They won't be able to message or call you.",
      confirmLabel: 'Block',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runWithProgress(context, () => repo.block(uid, profile));
  }
}

// ─── Hero section (cover + avatar + name + username) ─────────────────────────

class _BusinessHero extends ConsumerWidget {
  const _BusinessHero({required this.profile, required this.name});
  final UserProfile profile;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF1C1C1E) : Colors.white;
    final b = profile.business;

    // cover photo: use business banner if set, otherwise a gradient swatch
    final hasCover = b != null && profile.photoPath != null;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Cover
        Container(
          height: 180,
          width: double.infinity,
          decoration: BoxDecoration(
            // The owner's chosen header colour (Profile style), else the default.
            gradient: profile.look.theme?.gradient ??
                const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1A1A2E), Color(0xFF16213E), Color(0xFF0F3460)],
                ),
          ),
          child: hasCover
              ? StorageImage(
                  profile.photoPath!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                )
              : Center(
                  child: Icon(
                    Ionicons.businessOutline,
                    size: 60,
                    color: Colors.white.withValues(alpha: 0.3),
                  ),
                ),
        ),

        // Name / handle row below cover
        Container(
          margin: const EdgeInsets.only(top: 150),
          color: surface,
          padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      name.isEmpty ? 'Business' : name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  if (profile.verifiedBusiness) const Padding(padding: EdgeInsets.only(left: 6), child: BusinessVerifiedBadge(size: 24)),
                ],
              ),
              if (profile.phoneNumber != null) ...[
                const SizedBox(height: 2),
                Text(
                  '~${profile.phoneNumber!.replaceAll(' ', '')}',
                  style: TextStyle(
                    fontSize: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),

        // Avatar (overlapping cover and name card)
        Positioned(
          top: 100,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: surface, width: 4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: StatusAvatar(
                uid: profile.uid,
                name: name,
                photoPath: profile.photoPath,
                size: 86,
                heroTag: 'avatar-${profile.uid}',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Catalog preview (3-column grid, up to 6 items) ──────────────────────────

class _CatalogPreviewGrid extends StatelessWidget {
  const _CatalogPreviewGrid({required this.items, required this.onSeeAll});
  final List<CatalogItem> items;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(2),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            return GestureDetector(
              onTap: onSeeAll,
              child: item.imagePath != null
                  ? StorageImage(item.imagePath!, fit: BoxFit.cover)
                  : Container(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                      child: Icon(
                        Ionicons.imageOutline,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
            );
          },
        ),
      ],
    );
  }
}

// ─── Business hours row (expandable) ─────────────────────────────────────────

class _BusinessHoursRow extends StatefulWidget {
  const _BusinessHoursRow({required this.business, required this.dividerColor});
  final BusinessInfo business;
  final Color dividerColor;
  @override
  State<_BusinessHoursRow> createState() => _BusinessHoursRowState();
}

class _BusinessHoursRowState extends State<_BusinessHoursRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final open = isOpenNow(widget.business);
    final rows = weeklyHours(widget.business.workSchedule);
    final today = rows.firstWhere(
      (r) => r.day == weekdays[DateTime.now().weekday - 1],
      orElse: () => rows.first,
    );

    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(
                        today.day,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const Spacer(),
                      Text(
                        today.text,
                        style: TextStyle(
                          color: open
                              ? AppColors.success
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _expanded ? Ionicons.chevronUp : Ionicons.chevronDown,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          Divider(height: 1, color: widget.dividerColor),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.day,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Text(
                    row.text,
                    style: TextStyle(
                      color: row.closed
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          Divider(height: 1, color: widget.dividerColor),
        ] else
          Divider(height: 1, color: widget.dividerColor),
      ],
    );
  }
}

// ─── Shared row widgets ───────────────────────────────────────────────────────

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.text,
    required this.divider,
    required this.showDivider,
    this.onTap,
    this.accent = false,
    this.maxLines,
  });
  final IconData icon;
  final String text;
  final Color divider;
  final bool showDivider;
  final VoidCallback? onTap;
  final bool accent;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    text,
                    maxLines: maxLines,
                    overflow: maxLines != null ? TextOverflow.ellipsis : null,
                    style: TextStyle(
                      fontSize: 15,
                      color: accent ? theme.colorScheme.primary : null,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, indent: 50, color: divider),
      ],
    );
  }
}

/// "Disappearing messages" in a direct chat's contact info: the current timer, opens the picker.
class _DisappearingNavRow extends ConsumerWidget {
  const _DisappearingNavRow({required this.chatId, required this.divider});
  final String chatId;
  final Color divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(chatInfoProvider(chatId)).value;
    final me = ref.watch(currentUidProvider);
    if (info == null || me == null) return const SizedBox.shrink();
    return _NavRow(
      icon: Ionicons.timerOutline,
      title: 'Disappearing messages',
      trailing: disappearLabel(info.disappearAfterSec),
      divider: divider,
      showDivider: true,
      onTap: () => showDisappearingSheet(context, ref, info: info, me: me),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.divider,
    required this.showDivider,
    this.subtitle,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailing;
  final Color divider;
  final bool showDivider;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 2,
          ),
          leading: Icon(
            icon,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          subtitle: subtitle != null
              ? Text(subtitle!, style: theme.textTheme.bodySmall)
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (trailing != null)
                Text(
                  trailing!,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              const SizedBox(width: 4),
              if (onTap != null)
                Icon(
                  Ionicons.chevronForward,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
            ],
          ),
          onTap: onTap,
        ),
        if (showDivider) Divider(height: 1, indent: 56, color: divider),
      ],
    );
  }
}

class _DestructiveRow extends StatelessWidget {
  const _DestructiveRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    required this.showDivider,
    required this.divider,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool showDivider;
  final Color divider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 2,
          ),
          leading: Icon(icon, color: color, size: 20),
          title: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w500),
          ),
          onTap: onTap,
        ),
        if (showDivider) Divider(height: 1, indent: 56, color: divider),
      ],
    );
  }
}

// ─── Action button (icon + label, like WhatsApp quick actions) ────────────────

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF2C2C2E) : const Color(0xFFEEEEF0);
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(
                icon,
                size: 22,
                color: onTap == null
                    ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)
                    : theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: onTap == null
                    ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
