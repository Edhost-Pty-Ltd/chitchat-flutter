import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../../profile/data/profile_repository.dart';
import '../../../core/widgets/app_sheet.dart';
import '../data/status_repository.dart';
import 'close_friends_sheet.dart';

/// "Everyone" / "Hidden from 3" / "Only 5" (RN PrivacySettingsScreen statusLabel).
String statusPrivacyLabel(PrivacySettings p) => switch (p.statusAudience) {
      'except' => 'Hidden from ${p.statusExcludedUsers.length}',
      'only' => 'Only ${p.statusIncludedUsers.length}',
      _ => 'My contacts',
    };

/// Status privacy (RN StatusPrivacySheet). The choice is an account setting
/// in users/{uid}/private/settings and applies to statuses posted after it.
Future<void> showStatusPrivacySheet(BuildContext context) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _StatusPrivacySheet(),
    );

class _StatusPrivacySheet extends ConsumerWidget {
  const _StatusPrivacySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mySettingsProvider).value;
    if (settings == null) return const SizedBox(height: 240, child: Center(child: CircularProgressIndicator.adaptive()));
    final p = settings.privacy;
    final theme = Theme.of(context);

    Future<void> save(PrivacySettings next) async {
      try {
        await ref.read(profileRepositoryProvider).updatePrivacy(ref.read(currentUidProvider)!, next);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    Future<void> pick(String mode) async {
      final initial = mode == 'only' ? p.statusIncludedUsers : p.statusExcludedUsers;
      final picked = await pickContacts(
        context,
        title: mode == 'only' ? 'Only share with…' : 'Hide status from…',
        initial: initial,
        minSelection: mode == 'only' ? 1 : 0,
      );
      if (picked == null) return;
      await save(mode == 'only'
          ? p.copyWith(statusAudience: 'only', statusIncludedUsers: picked)
          : p.copyWith(statusAudience: 'except', statusExcludedUsers: picked));
    }

    Widget option(String mode, IconData icon, String title, String sub) {
      final selected = p.statusAudience == mode;
      final hint = !selected
          ? sub
          : switch (mode) {
              'only' => 'Shared with ${p.statusIncludedUsers.length} contact${p.statusIncludedUsers.length == 1 ? '' : 's'}',
              'except' => 'Hidden from ${p.statusExcludedUsers.length} contact${p.statusExcludedUsers.length == 1 ? '' : 's'}',
              _ => sub,
            };
      return ListTile(
        leading: Icon(icon, color: selected ? theme.colorScheme.primary : null),
        title: Text(title, style: selected ? TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w700) : null),
        subtitle: Text(hint),
        trailing: mode == 'contacts'
            ? Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? theme.colorScheme.primary : null)
            : const Icon(Icons.chevron_right),
        onTap: () => mode == 'contacts' ? save(p.copyWith(statusAudience: 'contacts')) : pick(mode),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Status privacy', style: theme.textTheme.titleLarge),
          Gap.h4,
          const Text('Choose who can see your status updates'),
          Gap.h12,
          option('contacts', Icons.public, 'My contacts', 'Share with all your contacts'),
          option('except', Icons.person_remove_outlined, 'My contacts except…', 'Share with all except selected people'),
          option('only', Icons.people_outline, 'Only share with…', 'Share with selected people only'),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.star_rounded, color: kCloseFriendsGreen),
            title: const Text('Close friends'),
            subtitle: Text(() {
              final n = ref.watch(closeFriendsProvider).value?.length ?? 0;
              return n == 0 ? 'Share a status with a smaller list' : '$n ${n == 1 ? 'person' : 'people'}';
            }()),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showCloseFriendsSheet(context),
          ),
          SwitchListTile.adaptive(
            secondary: const Icon(Icons.repeat),
            title: const Text('Allow resharing'),
            subtitle: Text(p.statusAllowReshare ? 'People who can see your status may reshare it' : 'Your statuses cannot be reshared'),
            value: p.statusAllowReshare,
            onChanged: (v) => save(p.copyWith(statusAllowReshare: v)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xs, Gap.lg, Gap.lg),
            child: Text(
              'Changes apply to status updates you post from now on.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
        ),
      ),
    );
  }
}
