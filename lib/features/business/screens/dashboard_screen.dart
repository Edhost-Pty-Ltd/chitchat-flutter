import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/providers/session.dart';
import '../../chats/providers/chat_providers.dart';
import '../../profile/data/profile_repository.dart';
import '../data/business_repository.dart';
import '../data/team_repository.dart';
import 'team_dashboard.dart';
import '../domain/business_hours.dart';

/// The Tools tab: the team dashboard (RN MultiAgentDashboardScreen), then,
/// for the business owner, their own analytics and profile checklist.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = ref.watch(teamDashboardProvider);
    final isOwner = team.value?.viewerRole == MemberRole.owner;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team dashboard'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.read(teamDashboardProvider.notifier).refresh(),
          ),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.invalidate(myStatsProvider);
          ref.invalidate(inboxProvider);
          await ref.read(teamDashboardProvider.notifier).refresh();
        },
        child: ListView(
          padding: const EdgeInsets.all(Gap.lg),
          children: [
            ...switch (team) {
              AsyncData(:final value) => teamDashboardSections(context, ref, value),
              AsyncError(:final error) when !team.hasValue => [
                  ErrorView(error: error, onRetry: () => ref.read(teamDashboardProvider.notifier).refresh()),
                ],
              _ => [const Padding(padding: EdgeInsets.all(Gap.xl), child: Center(child: CircularProgressIndicator.adaptive()))],
            },
            if (isOwner) const _OwnerAnalytics(),
            Gap.h32,
          ],
        ),
      ),
    );
  }
}

/// The owner's own numbers (users/{uid}/stats/counters), shown under the team
/// dashboard. Agents do not see them: they are the owner account's data.
class _OwnerAnalytics extends ConsumerWidget {
  const _OwnerAnalytics();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final stats = ref.watch(myStatsProvider).value ?? const <String, int>{};
    final inbox = (ref.watch(inboxProvider).value ?? const []).where((e) => !e.hidden && !e.removed).toList();
    final unread = ref.watch(totalUnreadProvider);
    final catalog = ref.watch(catalogProvider(me.uid)).value ?? const [];
    final collections = ref.watch(catalogCollectionsProvider(me.uid)).value ?? const [];
    final b = me.business;
    final groups = inbox.where((e) => e.isGroup).length;
    final direct = inbox.length - groups;
    final sent = stats['messagesSent'] ?? 0;
    final delivered = stats['messagesDelivered'] ?? 0;
    final read = stats['messagesRead'] ?? 0;

    final checklist = <(String, bool)>[
      ('Business name', me.displayName.isNotEmpty),
      ('Profile photo', me.photoPath != null),
      ('Email', b?.email?.isNotEmpty == true),
      ('Industry', b?.industry?.isNotEmpty == true),
      ('Description', me.about?.isNotEmpty == true),
      ('Work hours', hasSchedule(b?.workSchedule)),
      ('Physical address', b?.address?.city.isNotEmpty == true),
      ('Catalog item', catalog.isNotEmpty),
    ];
    final done = checklist.where((c) => c.$2).length;
    final score = (done / checklist.length * 100).round();

    return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('YOUR BUSINESS'),
            Text(me.displayName, style: Theme.of(context).textTheme.titleLarge),
            Text(b == null ? 'Hours not set' : (isOpenNow(b) ? 'Open now · ${todayHoursLabel(b)}' : 'Closed now · ${todayHoursLabel(b)}'), style: Theme.of(context).textTheme.bodySmall),
            Gap.h16,
            const SectionHeader('ANALYTICS'),
            Wrap(
              spacing: Gap.md,
              runSpacing: Gap.md,
              children: [
                _Stat(label: 'Unread', value: '$unread', sub: unread > 0 ? 'Needs attention' : 'All caught up', icon: Icons.mark_chat_unread_outlined, color: unread > 0 ? AppColors.danger : AppColors.textFaint),
                _Stat(label: 'Total chats', value: '${inbox.length}', sub: '$direct direct · $groups groups', icon: Icons.forum_outlined, color: const Color(0xFF10B981)),
                _Stat(label: 'Profile views', value: '${stats['profileViews'] ?? 0}', sub: 'One per person per day', icon: Icons.visibility_outlined, color: const Color(0xFF8B5CF6)),
                _Stat(
                  label: 'Catalog items',
                  value: '${catalog.length}',
                  sub: collections.isEmpty ? 'No collections yet' : '${collections.length} collection${collections.length == 1 ? '' : 's'}',
                  icon: Icons.storefront_outlined,
                  color: AppColors.warning,
                ),
              ],
            ),
            const SectionHeader('MESSAGE ANALYTICS'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: Column(children: [
                  _Bar(label: 'Sent', value: sent, total: sent, color: Theme.of(context).colorScheme.primary),
                  _Bar(label: 'Delivered', value: delivered, total: sent, color: const Color(0xFF0891B2)),
                  _Bar(label: 'Read', value: read, total: sent, color: const Color(0xFF10B981)),
                  Gap.h8,
                  Text(
                    'Delivered and read count each recipient once. Read receipts turned off by a recipient are not counted.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ]),
              ),
            ),
            const SectionHeader('PROFILE COMPLETENESS'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text('$score%', style: Theme.of(context).textTheme.headlineMedium),
                      Gap.w12,
                      Expanded(child: LinearProgressIndicator(value: score / 100, minHeight: 8, borderRadius: BorderRadius.circular(4))),
                    ]),
                    Gap.h8,
                    for (final (label, ok) in checklist)
                      Row(children: [
                        Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: ok ? AppColors.success : AppColors.textFaint),
                        Gap.w8,
                        Text(label),
                      ]),
                    if (score < 100) ...[
                      Gap.h8,
                      FilledButton.tonal(onPressed: () => context.push(Routes.businessProfile), child: const Text('Complete your profile')),
                    ],
                  ],
                ),
              ),
            ),
            const SectionHeader('QUICK ACTIONS'),
            Card(
              child: Column(children: [
                ListTile(leading: const Icon(Icons.storefront_outlined), title: const Text('Edit business profile'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(Routes.businessProfile)),
                ListTile(leading: const Icon(Icons.inventory_2_outlined), title: const Text('Manage catalog'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(Routes.catalog)),
                ListTile(leading: const Icon(Icons.campaign_outlined), title: const Text('Broadcast lists'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(Routes.broadcasts)),
                ListTile(leading: const Icon(Icons.manage_accounts_outlined), title: const Text('Account settings'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(Routes.account)),
              ]),
            ),
            Gap.h16,
            Text('Metrics update live as activity happens.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.sub, required this.icon, required this.color});

  final String label;
  final String value;
  final String sub;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, _) {
        final width = (MediaQuery.of(context).size.width.clamp(0, kMaxContentWidth) - Gap.lg * 2 - Gap.md) / 2;
        return SizedBox(
          width: width,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(Gap.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color),
                Gap.h8,
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
                Text(label, style: Theme.of(context).textTheme.titleSmall),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        );
      });
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.total, required this.color});

  final String label;
  final int value;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : (value / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(children: [
        SizedBox(width: 80, child: Text(label)),
        Expanded(child: LinearProgressIndicator(value: pct, color: color, minHeight: 8, borderRadius: BorderRadius.circular(4))),
        SizedBox(width: 72, child: Text('$value${total > 0 && label != 'Sent' ? ' · ${(pct * 100).round()}%' : ''}', textAlign: TextAlign.end)),
      ]),
    );
  }
}
