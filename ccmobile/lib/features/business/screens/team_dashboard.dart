import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/data/presence_service.dart';
import '../data/team_repository.dart';
import 'add_agent_screen.dart';
import '../../../core/widgets/app_sheet.dart';

/// Team dashboard sections (RN MultiAgentDashboardScreen): company, my agent
/// workspace, and for owners/admins the team overview and roster; then the
/// business profile every member sees.
List<Widget> teamDashboardSections(BuildContext context, WidgetRef ref, TeamDashboard d) => [
      _CompanyHero(d: d),
      Gap.h12,
      _MyWorkspace(d: d),
      if (d.canViewTeam) ...[
        const SectionHeader('TEAM OVERVIEW'),
        _TeamOverview(d: d),
        SectionHeader(
          'YOUR TEAM',
          trailing: d.canManage
              ? FilledButton.icon(
                  onPressed: () => openAddAgent(context, businessId: d.businessId),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Add agent'),
                )
              : null,
        ),
        if (!d.canManage)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: Text(
              'To add an agent, use ChitChat Business on your phone: the agent needs to be with you for a face scan.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        _Roster(d: d),
      ] else ...[
        Gap.h12,
        const _AgentOnlyNote(),
      ],
      const SectionHeader('BUSINESS PROFILE'),
      _BusinessProfile(d: d),
      Padding(
        padding: const EdgeInsets.only(top: Gap.sm),
        child: Text(
          "Company details come from the business owner's profile and stay the same for every agent.",
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ];

const _availabilityMeta = {
  AgentAvailability.available: ('Available', Icons.check_circle_outline_rounded, Color(0xFF16A34A)),
  AgentAvailability.busy: ('Busy', Icons.remove_circle_outline_rounded, Color(0xFFDC2626)),
  AgentAvailability.away: ('Away', Icons.schedule_rounded, Color(0xFFD97706)),
};

const _roleColor = {
  MemberRole.owner: Color(0xFFD97706),
  MemberRole.admin: Color(0xFF7C3AED),
  MemberRole.agent: AppColors.blue,
};

String _humanize(String v) => v.isEmpty ? 'Not set' : v.replaceAll('_', ' ').replaceFirstMapped(RegExp(r'^\w'), (m) => m[0]!.toUpperCase());

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'TM';
  return parts.take(2).map((p) => String.fromCharCode(p.runes.first)).join().toUpperCase();
}

String _since(DateTime? d) {
  if (d == null) return 'recently';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[d.month - 1]} ${d.year}';
}

/// "Today", "3d ago", "2mo ago" (RN formatRelative).
String _relative(DateTime? d) {
  if (d == null) return 'Not yet';
  final diff = DateTime.now().difference(d);
  if (diff.inDays < 1) return 'Today';
  if (diff.inDays < 2) return 'Yesterday';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  final months = diff.inDays ~/ 30;
  return months < 12 ? '${months}mo ago' : '${months ~/ 12}y ago';
}

class _CompanyHero extends StatelessWidget {
  const _CompanyHero({required this.d});
  final TeamDashboard d;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = switch (d.plan) {
      'pro' => ('Pro plan', const Color(0xFF7C3AED)),
      'enterprise' => ('Enterprise', const Color(0xFFD97706)),
      _ => ('Free plan', const Color(0xFF64748B)),
    };
    final c = d.company;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Gap.lg),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [theme.colorScheme.primary, AppColors.blue]),
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: const Icon(Icons.business_rounded, color: Colors.white, size: 27),
          ),
          Gap.w12,
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(c.businessName, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                Gap.w8,
                _Pill(text: plan.$1, color: plan.$2),
              ]),
              Gap.h4,
              Text('Managed by ${c.ownerDisplayName ?? 'Business owner'} · since ${_since(d.createdAt)}', style: theme.textTheme.bodySmall),
              Gap.h8,
              Wrap(spacing: Gap.sm, runSpacing: Gap.xs, children: [
                if (c.industry != null) _Pill(text: c.industry!, color: AppColors.blue),
                _Fact(icon: Icons.sell_outlined, text: '${c.catalogItemCount} item${c.catalogItemCount == 1 ? '' : 's'}'),
                _Fact(icon: Icons.alt_route_rounded, text: _humanize(d.routing)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// My role, face state and availability (every member).
class _MyWorkspace extends ConsumerStatefulWidget {
  const _MyWorkspace({required this.d});
  final TeamDashboard d;
  @override
  ConsumerState<_MyWorkspace> createState() => _MyWorkspaceState();
}

class _MyWorkspaceState extends ConsumerState<_MyWorkspace> {
  bool _saving = false;

  Future<void> _set(AgentAvailability? status) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(teamDashboardProvider.notifier).setAvailability(status);
    } catch (e) {
      if (mounted) showSnack(context, AppException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final theme = Theme.of(context);
    final enrolled = d.me?.faceEnrolled ?? false;
    final active = d.viewerStatus == MemberStatus.active;
    final companion = ref.watch(isCompanionProvider);
    // Owners never go through assisted face enrollment; it only applies to staff.
    final showFace = d.viewerRole != MemberRole.owner;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Gap.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('My agent workspace', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                Text('${_humanize(d.viewerRole.name)} · ${_humanize(d.viewerStatus.name)}', style: theme.textTheme.bodySmall),
              ]),
            ),
            if (showFace)
              _Pill(
                text: enrolled ? 'Face enrolled' : 'Face pending',
                color: enrolled ? const Color(0xFF15803D) : const Color(0xFFB45309),
                icon: enrolled ? Icons.verified_user_outlined : Icons.schedule_rounded,
              ),
          ]),
          Gap.h12,
          Text('Set your availability for your team.', style: theme.textTheme.bodySmall),
          Gap.h8,
          Row(children: [
            for (final entry in _availabilityMeta.entries) ...[
              Expanded(
                child: _AvailabilityChoice(
                  label: entry.value.$1,
                  icon: entry.value.$2,
                  color: entry.value.$3,
                  selected: d.viewerAvailability == entry.key,
                  onTap: (_saving || companion || !active)
                      ? null
                      : () => _set(d.viewerAvailability == entry.key ? null : entry.key),
                ),
              ),
              if (entry.key != AgentAvailability.away) Gap.w8,
            ],
          ]),
          if (companion || !active) ...[
            Gap.h8,
            Text(
              companion
                  ? "Availability is managed on the agent's primary device."
                  : 'Your manager must finish your face enrollment before your agent access becomes active.',
              style: theme.textTheme.bodySmall?.copyWith(color: companion ? null : const Color(0xFF92400E)),
            ),
          ],
        ]),
      ),
    );
  }
}

class _AvailabilityChoice extends StatelessWidget {
  const _AvailabilityChoice({required this.label, required this.icon, required this.color, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.1) : null,
              border: Border.all(color: selected ? color : Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            child: Opacity(
              opacity: onTap == null && !selected ? 0.5 : 1,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 17, color: color),
                Gap.w4,
                Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: selected ? color : null))),
              ]),
            ),
          ),
        ),
      );
}

/// Face enrollment ring, availability breakdown and the four totals.
class _TeamOverview extends StatelessWidget {
  const _TeamOverview({required this.d});
  final TeamDashboard d;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = d.totalAgents == 0 ? 0.0 : d.enrolledAgents / d.totalAgents;
    final ringColor = pct >= 0.75 ? const Color(0xFF16A34A) : pct >= 0.4 ? const Color(0xFFD97706) : const Color(0xFFDC2626);
    final staff = d.staff;
    int count(AgentAvailability? a) => staff.where((s) => s.availability == a).length;
    final totals = [
      ('Total', d.totalAgents, const Color(0xFF8B5CF6)),
      ('Active', d.activeAgents, const Color(0xFF16A34A)),
      ('Available', d.availableAgents, const Color(0xFF0891B2)),
      ('Enrolled', d.enrolledAgents, const Color(0xFFD97706)),
    ];
    final maxTotal = totals.map((t) => t.$2).fold(1, (a, b) => a > b ? a : b);
    return Column(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(Gap.lg),
              child: Column(children: [
                Text('Face enrollment', style: theme.textTheme.titleSmall),
                Gap.h12,
                SizedBox(
                  width: 96,
                  height: 96,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: pct),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Stack(fit: StackFit.expand, children: [
                      CircularProgressIndicator(value: v, strokeWidth: 10, color: ringColor, backgroundColor: ringColor.withValues(alpha: 0.15)),
                      Center(child: Text('${(v * 100).round()}%', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                    ]),
                  ),
                ),
                Gap.h8,
                Text('${d.enrolledAgents} of ${d.totalAgents} agents', style: theme.textTheme.bodySmall),
              ]),
            ),
          ),
        ),
        Gap.w12,
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(Gap.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Availability', style: theme.textTheme.titleSmall),
                Gap.h12,
                for (final e in _availabilityMeta.entries) _Breakdown(label: e.value.$1, color: e.value.$3, value: count(e.key)),
                _Breakdown(label: 'Not set', color: const Color(0xFF94A3B8), value: count(null)),
              ]),
            ),
          ),
        ),
      ]),
      Gap.h12,
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(children: [
            for (final (label, value, color) in totals)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Gap.xs),
                child: Row(children: [
                  SizedBox(width: 78, child: Text(label)),
                  Expanded(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: value / maxTotal),
                      duration: const Duration(milliseconds: 800),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(value: v, color: color, minHeight: 10, borderRadius: BorderRadius.circular(5)),
                    ),
                  ),
                  SizedBox(width: 36, child: Text('$value', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
          ]),
        ),
      ),
    ]);
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.label, required this.color, required this.value});
  final String label;
  final Color color;
  final int value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          Gap.w8,
          Expanded(child: Text(label)),
          Text('$value', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Roster extends StatelessWidget {
  const _Roster({required this.d});
  final TeamDashboard d;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (var i = 0; i < d.agents.length; i++) ...[
            _AgentRow(agent: d.agents[i], dashboard: d),
            if (i < d.agents.length - 1) const Divider(height: 1, indent: 72),
          ],
          if (d.staff.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
              child: Text(
                'Add the people who answer customers for you. Each agent signs in on their own phone with their number and a face check.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ]),
      );
}

class _AgentRow extends ConsumerWidget {
  const _AgentRow({required this.agent, required this.dashboard});
  final TeamAgent agent;
  final TeamDashboard dashboard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final online = ref.watch(presenceProvider(agent.agentId)).value?.online ?? false;
    final status = _availabilityMeta[agent.availability];
    final roleColor = _roleColor[agent.role]!;
    final isMe = agent.agentId == dashboard.viewerId;
    return InkWell(
      onTap: () => showAgentSheet(context, agent: agent, dashboard: dashboard),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: roleColor,
              child: Text(_initials(agent.displayName), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
            if (online)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(color: AppColors.success, shape: BoxShape.circle, border: Border.all(color: theme.cardColor, width: 2)),
                ),
              ),
          ]),
          Gap.w12,
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(isMe ? '${agent.displayName} (you)' : agent.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                Gap.w8,
                _Pill(text: _humanize(agent.role.name), color: roleColor),
              ]),
              Gap.h4,
              Wrap(spacing: Gap.md, children: [
                _Fact(dot: status?.$3 ?? const Color(0xFF94A3B8), text: status?.$1 ?? 'Not set'),
                _Fact(icon: Icons.calendar_today_outlined, text: _relative(agent.addedAt)),
                if (agent.status == MemberStatus.provisioned) const _Fact(icon: Icons.hourglass_top_rounded, text: 'Setup pending'),
              ]),
            ]),
          ),
          if (agent.role != MemberRole.owner)
            Tooltip(
              message: agent.faceEnrolled ? 'Face enrolled' : 'Face enrollment pending',
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: agent.faceEnrolled ? const Color(0xFF16A34A) : const Color(0xFFD97706), shape: BoxShape.circle),
              ),
            ),
          if (!isMe)
            IconButton(
              tooltip: 'Message ${agent.displayName}',
              icon: Icon(Icons.chat_bubble_rounded, color: theme.colorScheme.primary, size: 20),
              onPressed: () => _message(context, ref, agent),
            ),
          const Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }
}

Future<void> _message(BuildContext context, WidgetRef ref, TeamAgent agent) async {
  final router = GoRouter.of(context);
  final id = await runWithProgress(
    context,
    () => ref.read(chatRepositoryProvider).openDirectChat(agent.agentId),
    label: 'Opening chat...',
  );
  if (id != null) router.push(Routes.chat(id));
}

/// One team member's dashboard (RN AgentDashboardSheet).
Future<void> showAgentSheet(BuildContext context, {required TeamAgent agent, required TeamDashboard dashboard}) =>
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AgentSheet(agent: agent, dashboard: dashboard),
    );

class _AgentSheet extends ConsumerWidget {
  const _AgentSheet({required this.agent, required this.dashboard});
  final TeamAgent agent;
  final TeamDashboard dashboard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pending = !agent.faceEnrolled && agent.role != MemberRole.owner;
    final c = dashboard.company;
    final status = _availabilityMeta[agent.availability];
    Widget item(IconData icon, String label, String value, Color color) => SizedBox(
          width: (MediaQuery.sizeOf(context).width - Gap.lg * 2 - Gap.sm) / 2,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(Gap.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color, size: 19),
                Gap.h4,
                Text(label, style: theme.textTheme.bodySmall),
                Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.xl),
        children: [
          Row(children: [
            CircleAvatar(
              radius: 31,
              backgroundColor: _roleColor[agent.role],
              child: Text(_initials(agent.displayName), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            ),
            Gap.w16,
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(agent.displayName, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                Text('${_humanize(agent.role.name)} at ${c.businessName}', style: theme.textTheme.bodyMedium),
                if (agent.phoneNumber != null) Text(prettyPhone(agent.phoneNumber), style: theme.textTheme.bodySmall),
              ]),
            ),
          ]),
          const SectionHeader('AGENT DASHBOARD'),
          Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
            item(Icons.monitor_heart_outlined, 'Availability', status?.$1 ?? 'Not set', AppColors.blue),
            item(
              pending ? Icons.schedule_rounded : Icons.verified_user_outlined,
              'Face enrollment',
              agent.role == MemberRole.owner ? 'Not needed' : (pending ? 'Pending' : 'Encrypted'),
              pending ? const Color(0xFFD97706) : const Color(0xFF16A34A),
            ),
            item(Icons.person_outline_rounded, 'Company role', _humanize(agent.role.name), const Color(0xFF8B5CF6)),
            item(Icons.calendar_today_outlined, 'Added', agent.addedAt == null ? 'Unknown' : '${agent.addedAt!.day}/${agent.addedAt!.month}/${agent.addedAt!.year}', const Color(0xFF0891B2)),
          ]),
          if (dashboard.canManage && pending) ...[
            Gap.h16,
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                openAddAgent(context, businessId: dashboard.businessId, existing: agent);
              },
              icon: const Icon(Icons.face_retouching_natural_rounded),
              label: const Text('Finish face enrollment'),
            ),
          ],
          if (agent.agentId != dashboard.viewerId) ...[
            Gap.h8,
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _message(context, ref, agent);
              },
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: Text('Message ${agent.firstName ?? agent.displayName}'),
            ),
          ],
          const SectionHeader('COMPANY'),
          _BusinessProfile(d: dashboard),
        ],
      ),
    );
  }
}

class _AgentOnlyNote extends StatelessWidget {
  const _AgentOnlyNote();
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.work_outline_rounded, color: Theme.of(context).colorScheme.primary),
            Gap.w12,
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Your personal agent dashboard', style: TextStyle(fontWeight: FontWeight.w700)),
                Gap.h4,
                Text(
                  'You can see company details and set your own availability. The team list and management tools are only for business owners and admins.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _BusinessProfile extends StatelessWidget {
  const _BusinessProfile({required this.d});
  final TeamDashboard d;

  @override
  Widget build(BuildContext context) {
    final c = d.company;
    final hours = c.scheduleDays == 0 ? 'Not set' : 'Set for ${c.scheduleDays} day${c.scheduleDays == 1 ? '' : 's'} a week';
    final rows = <(IconData, String, String)>[
      (Icons.work_outline_rounded, 'Industry', c.industry ?? 'Not set'),
      (Icons.mail_outline_rounded, 'Email', c.email ?? 'Not set'),
      (Icons.public_rounded, 'Website', c.website ?? 'Not set'),
      (Icons.schedule_rounded, 'Hours', hours),
      if (c.address != null) (Icons.location_on_outlined, 'Address', c.address!),
      (
        Icons.sell_outlined,
        'Catalog',
        '${c.catalogItemCount} item${c.catalogItemCount == 1 ? '' : 's'} · ${c.catalogCollectionCount} collection${c.catalogCollectionCount == 1 ? '' : 's'}',
      ),
      (Icons.alt_route_rounded, 'Chat routing', '${_humanize(d.routing)}${d.autoAssign ? ' · auto-assign on' : ''}'),
      if (c.about != null) (Icons.info_outline_rounded, 'About', c.about!),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
        child: Column(children: [
          for (final (icon, label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.sm),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, size: 18, color: AppColors.blue),
                Gap.w12,
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    Text(value),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.full)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 3)],
          Text(text, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.text, this.icon, this.dot});
  final String text;
  final IconData? icon;
  final Color? dot;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).textTheme.bodySmall?.color;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (dot != null) Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
      if (icon != null) Icon(icon, size: 12, color: color),
      const SizedBox(width: 4),
      Text(text, style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
