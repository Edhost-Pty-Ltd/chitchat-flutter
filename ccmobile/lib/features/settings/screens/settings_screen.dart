import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../security/widgets/security_widgets.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../auth/providers/session.dart';
import '../../business/data/business_plan.dart';
import '../../auth/providers/session_actions.dart';
import '../../../core/widgets/app_sheet.dart';

/// The "You" tab, laid out like WhatsApp Settings: profile card, then
/// grouped sections. Companions see only what they may use.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _Item {
  const _Item(this.icon, this.label, this.route, {this.keywords = ''});
  final IconData icon;
  final String label;
  final String route;
  final String keywords;
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _searching = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final brand = ref.watch(brandProvider);
    final f = brand.features;
    final companion = ref.watch(isCompanionProvider);

    final business = [
      if (brand.isBusiness && !companion)
        const _Item(
          Icons.workspace_premium_outlined,
          'Subscription',
          Routes.subscription,
          keywords: 'plans premium cloud backup agents billing growth team',
        ),
      if (brand.isBusiness && !companion)
        const _Item(
          Icons.storefront_outlined,
          'Business profile',
          Routes.businessProfile,
          keywords: 'hours address',
        ),
      if (brand.isBusiness && f.catalog)
        const _Item(
          Icons.shopping_bag_outlined,
          'Catalog',
          Routes.catalog,
          keywords: 'products',
        ),
      if (brand.isBusiness && f.broadcast)
        const _Item(
          Icons.campaign_outlined,
          'Business broadcasts',
          Routes.broadcasts,
          keywords: 'lists',
        ),
      if (brand.isBusiness && f.chatLabels)
        const _Item(Icons.label_outline_rounded, 'Labels', Routes.labels),
    ];
    final tools = [
      if (f.calendar)
        const _Item(
          Icons.event_outlined,
          'Events',
          Routes.calendar,
          keywords: 'meetings calendar',
        ),
      const _Item(
        Icons.laptop_mac_rounded,
        'Linked devices',
        Routes.linkedDevices,
        keywords: 'companion qr',
      ),
      const _Item(
        Icons.lock_outline_rounded,
        'App security',
        Routes.appSecurity,
        keywords: 'pin biometrics fingerprint face lock unlock',
      ),
    ];
    final account = [
      if (!companion)
        const _Item(
          Icons.key_outlined,
          'Account',
          Routes.account,
          keywords: 'number delete',
        ),
      if (!companion)
        const _Item(
          Icons.lock_outline_rounded,
          'Privacy centre',
          Routes.privacy,
          keywords: 'privacy blocked last seen encryption data permissions who can message two-step security',
        ),
      const _Item(
        Icons.star_outline_rounded,
        'Starred messages',
        Routes.starred,
        keywords: 'saved bookmark favourite',
      ),
      const _Item(
        Icons.chat_outlined,
        'Chats',
        Routes.appearance,
        keywords: 'theme dark wallpaper appearance',
      ),
      const _Item(
        Icons.notifications_none_rounded,
        'Notifications',
        Routes.notifications,
        keywords: 'sound',
      ),
      if (!kIsWeb)
        const _Item(
          Icons.history_rounded,
          'Chat history',
          Routes.chatHistory,
          keywords: 'keep save messages backup 72 hours',
        ),
      const _Item(
        Icons.auto_awesome_outlined,
        "What's new",
        Routes.whatsNew,
        keywords: 'new features updates release',
      ),
      const _Item(
        Icons.swap_vert_rounded,
        'Storage and data',
        Routes.storage,
        keywords: 'cache data video calls quality',
      ),
      const _Item(
        Icons.data_usage_rounded,
        'My ChitChat usage',
        Routes.usage,
        keywords: 'data used saved storage messages calls minutes statistics',
      ),
    ];

    bool match(_Item i) =>
        _query.isEmpty ||
        '${i.label} ${i.keywords}'.toLowerCase().contains(_query);
    Widget rows(List<_Item> items) {
      final shown = items.where(match).toList();
      if (shown.isEmpty) return const SizedBox.shrink();
      return GroupedSection(
        children: [
          for (final i in shown)
            GroupedRow(
              icon: i.icon,
              label: i.label,
              onTap: () => context.push(i.route),
            ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: groupedBackground(context),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: TopButtonsBar(
                    title: 'Settings',
                leading: [
                  RoundIconButton(
                    icon: _searching
                        ? Icons.close_rounded
                        : Icons.search_rounded,
                    tooltip: _searching ? 'Close search' : 'Search settings',
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      _query = '';
                    }),
                  ),
                ],
                trailing: [
                  RoundIconButton(
                    icon: Icons.qr_code_2_rounded,
                    tooltip: 'My QR code',
                    onPressed: () => _showQr(context, me.uid, me.bestName),
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: LargeTitle('Settings')),
            if (_searching)
              SliverToBoxAdapter(
                child: SearchPill(
                  hint: 'Search settings',
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
            if (_query.isEmpty && !companion) const SliverToBoxAdapter(child: SecurityAlertBanner()),
            if (_query.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
                  child: Material(
                    color: groupedCard(context),
                    borderRadius: BorderRadius.circular(22),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: companion
                          ? null
                          : () => context.push(Routes.editProfile),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Avatar(
                              name: me.bestName,
                              photoPath: me.photoPath,
                              size: 62,
                              heroTag: 'my-avatar',
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    me.bestName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    companion
                                        ? 'Managed on your primary device'
                                        : (me.about?.isNotEmpty == true
                                              ? me.about!
                                              : (me.phoneNumber != null
                                                    ? prettyPhone(
                                                        me.phoneNumber!,
                                                      )
                                                    : 'Hey there! I am using ${brand.appName}')),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!companion)
                              Icon(
                                Icons.chevron_right_rounded,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // ChitChat Business: the plan, front and centre.
            if (brand.isBusiness && !companion && _query.isEmpty)
              const SliverToBoxAdapter(child: _PlanBanner()),
            SliverToBoxAdapter(child: rows(business)),
            SliverToBoxAdapter(child: rows(tools)),
            SliverToBoxAdapter(child: rows(account)),
            SliverToBoxAdapter(
              child: GroupedSection(
                children: [
                  if (match(
                    const _Item(
                      Icons.help_outline,
                      'Help',
                      '',
                      keywords: 'support',
                    ),
                  ))
                    GroupedRow(
                      icon: Icons.help_outline_rounded,
                      label: 'Help and feedback',
                      onTap: () => launchUrl(
                        Uri.parse(brand.supportUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  if (match(
                    const _Item(Icons.shield_outlined, 'Privacy policy', ''),
                  ))
                    GroupedRow(
                      icon: Icons.shield_outlined,
                      label: 'Privacy policy',
                      onTap: () => launchUrl(
                        Uri.parse(brand.privacyUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  if (match(
                    const _Item(
                      Icons.people_outline,
                      'Invite a friend',
                      '',
                      keywords: 'share',
                    ),
                  ))
                    GroupedRow(
                      icon: Icons.people_outline_rounded,
                      label: 'Invite a friend',
                      onTap: () => SharePlus.instance.share(
                        ShareParams(text: brand.inviteMessage),
                      ),
                    ),
                  if (match(
                    const _Item(
                      Icons.info_outline,
                      'About',
                      '',
                      keywords: 'version',
                    ),
                  ))
                    GroupedRow(
                      icon: Icons.info_outline_rounded,
                      label: 'About',
                      onTap: () => context.push(Routes.about),
                    ),
                ],
              ),
            ),
            if (_query.isEmpty)
              SliverToBoxAdapter(
                child: GroupedSection(
                  children: [
                    GroupedRow(
                      icon: Icons.logout_rounded,
                      label: 'Sign out',
                      destructive: true,
                      onTap: () async {
                        final ok = await confirm(
                          context,
                          title: 'Sign out?',
                          message:
                              'You can sign back in with your phone number.',
                          confirmLabel: 'Sign out',
                          destructive: true,
                        );
                        if (ok && context.mounted) {
                          await runWithProgress(
                            context,
                            () => ref.read(sessionActionsProvider).signOut(),
                            label: 'Signing out...',
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            tabBarClearance,
          ],
        ),
      ),
    );
  }

  /// "My QR code": others scan it to open a chat with you.
  void _showQr(BuildContext context, String uid, String name) {
    showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: QrImageView(
                  data: 'chitchat://user/$uid',
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Show this code so people can find you on ${ref.read(brandProvider).appName}.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Settings (Business app only): the current plan and the way to upgrade.
class _PlanBanner extends ConsumerWidget {
  const _PlanBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(myPlanProvider).value ?? MyPlan.starter;
    final paid = plan.tier != PlanTier.starter;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Routes.subscription),
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4F46E5), Color(0xFF7C3AED), Color(0xFF0EA5E9)]),
            ),
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), shape: BoxShape.circle),
                child: const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFDE68A)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${plan.info.name} plan', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                    paid
                        ? 'Cloud backup ${plan.info.backupGb} GB · up to ${plan.info.agents} agents'
                        : 'Upgrade for cloud backup of your chats and more agents',
                    style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                  ),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Text(paid ? 'Manage' : 'Upgrade',
                    style: const TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.w800, fontSize: 13)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
