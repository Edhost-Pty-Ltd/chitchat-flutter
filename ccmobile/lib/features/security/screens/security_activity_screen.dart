import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/state_views.dart';
import '../data/account_security.dart';
import '../widgets/security_widgets.dart';

/// Settings > Security activity: sign-ins, linked devices and PIN changes on this account.
class SecurityActivityScreen extends ConsumerWidget {
  const SecurityActivityScreen({super.key});

  static IconData iconFor(String type) => switch (type) {
        'newSignIn' => Icons.login,
        'newLinkedDevice' => Icons.devices_other_outlined,
        'pinSet' || 'pinChanged' || 'pinResetRequested' => Icons.pin_outlined,
        'pinRemoved' => Icons.lock_open_outlined,
        'pinLocked' => Icons.lock_clock_outlined,
        'recoveryEmailSet' => Icons.alternate_email,
        'secured' => Icons.verified_user_outlined,
        _ => Icons.security_outlined,
      };

  static String when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return DateFormat('d MMM y, HH:mm').format(t);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(securityEventsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Security activity')),
      body: AsyncValueView(
        value: events,
        onRetry: () => ref.invalidate(securityEventsProvider),
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(
          icon: Icons.shield_outlined,
          title: 'Nothing to review',
          message: 'New sign-ins, linked devices and PIN changes show up here.',
        ),
        data: (list) => ReadableWidth(
          child: ListView(
            padding: const EdgeInsets.only(bottom: Gap.xxl),
            children: [
              const SecurityAlertBanner(),
              Gap.h8,
              SettingsGroup(children: [
                for (final e in list)
                  SettingsRow(
                    icon: iconFor(e.type),
                    color: e.alert && !e.resolved ? const Color(0xFFF59E0B) : null,
                    title: e.title,
                    subtitle: [if (e.place != null) e.place!, if (e.body != null) e.body!, when(e.at)].join('\n'),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                child: Text('Entries are kept for 6 months.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
