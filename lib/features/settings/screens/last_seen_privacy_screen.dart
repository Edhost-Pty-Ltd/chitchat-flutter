import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';
import '../../profile/providers/display_name.dart';

/// Settings > Privacy > Last seen & online (WhatsApp). Saved in
/// users/{uid}/private/settings.privacy; the functions turn it into who may
/// read my presence (presenceAccess) and the database rules enforce it, so
/// a modified app cannot read it either. "My contacts" are the people I
/// have chatted with (the same meaning as for calls and groups).
class LastSeenPrivacyScreen extends ConsumerWidget {
  const LastSeenPrivacyScreen({super.key});

  static String label(PrivacySettings p) => switch (p.lastSeen) {
        PrivacyLevel.everyone => 'Everyone',
        PrivacyLevel.contacts => p.lastSeenExcept.isEmpty ? 'My contacts' : 'My contacts except ${p.lastSeenExcept.length}',
        PrivacyLevel.nobody => 'Nobody',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mySettingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Last seen & online')),
      body: AsyncValueView(
        value: settings,
        onRetry: () => ref.invalidate(mySettingsProvider),
        data: (s) {
          final p = s.privacy;
          final uid = ref.read(currentUidProvider)!;
          Future<void> save(PrivacySettings next) async {
            try {
              await ref.read(profileRepositoryProvider).updatePrivacy(uid, next);
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          final mode = p.lastSeen == PrivacyLevel.contacts && p.lastSeenExcept.isNotEmpty ? 'except' : p.lastSeen.wire;
          final actions = <String, VoidCallback>{};
          Widget option(String value, String title, VoidCallback onTap, {String? subtitle}) {
            actions[value] = onTap;
            return RadioListTile<String>.adaptive(
              value: value,
              title: Text(title),
              subtitle: subtitle == null ? null : Text(subtitle),
              // Tapping the chosen "except" again edits the list.
              toggleable: value == 'except',
            );
          }
          return RadioGroup<String>(
            groupValue: mode,
            onChanged: (v) => actions[v ?? 'except']?.call(),
            child: ListView(children: [
              const SectionHeader('WHO CAN SEE MY LAST SEEN'),
              option('Everyone', 'Everyone', () => save(p.copyWith(lastSeen: PrivacyLevel.everyone, lastSeenExcept: const []))),
              option('Contacts', 'My contacts', () => save(p.copyWith(lastSeen: PrivacyLevel.contacts, lastSeenExcept: const [])),
                  subtitle: 'People you have chatted with'),
              option('except', 'My contacts except…', () async {
                final picked = await Navigator.of(context).push<List<String>>(
                  MaterialPageRoute(builder: (_) => _ExceptPicker(initial: p.lastSeenExcept)),
                );
                if (picked == null) return;
                await save(p.copyWith(lastSeen: PrivacyLevel.contacts, lastSeenExcept: picked));
              }, subtitle: p.lastSeenExcept.isEmpty ? null : '${p.lastSeenExcept.length} excluded'),
              option('Nobody', 'Nobody', () => save(p.copyWith(lastSeen: PrivacyLevel.nobody, lastSeenExcept: const []))),
              const SectionHeader('WHO CAN SEE WHEN I\'M ONLINE'),
              RadioGroup<bool>(
                groupValue: p.onlineSameAsLastSeen,
                onChanged: (v) => save(p.copyWith(onlineSameAsLastSeen: v ?? false)),
                child: const Column(children: [
                  RadioListTile<bool>.adaptive(value: false, title: Text('Everyone')),
                  RadioListTile<bool>.adaptive(value: true, title: Text('Same as last seen')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Text(
                  "If you don't share your last seen, you won't be able to see other people's last seen. "
                  'Blocked people never see it.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Pick who is left out (from the people I have chatted with).
class _ExceptPicker extends ConsumerStatefulWidget {
  const _ExceptPicker({required this.initial});
  final List<String> initial;
  @override
  ConsumerState<_ExceptPicker> createState() => _ExceptPickerState();
}

class _ExceptPickerState extends ConsumerState<_ExceptPicker> {
  late final Set<String> _chosen = {...widget.initial};
  late final Future<List<String>> _peers = _load();

  Future<List<String>> _load() async {
    final uid = ref.read(currentUidProvider)!;
    final q = await ref.read(firestoreProvider).collection('users').doc(uid).collection('peers').limit(1000).get();
    return [for (final d in q.docs) if (d.id != uid) d.id];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hide my last seen from'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, _chosen.toList()), child: const Text('Done')),
        ],
      ),
      body: FutureBuilder<List<String>>(
        future: _peers,
        builder: (context, snap) {
          if (!snap.hasData) {
            return snap.hasError ? Center(child: Text('${snap.error}')) : const Center(child: CircularProgressIndicator.adaptive());
          }
          final peers = snap.data!;
          if (peers.isEmpty) return const Center(child: Text('Nobody yet: chat with someone first.'));
          return ListView.builder(
            itemCount: peers.length,
            itemBuilder: (_, i) => _PeerTile(
              uid: peers[i],
              chosen: _chosen.contains(peers[i]),
              onTap: () => setState(() => _chosen.contains(peers[i]) ? _chosen.remove(peers[i]) : _chosen.add(peers[i])),
            ),
          );
        },
      ),
    );
  }
}

class _PeerTile extends ConsumerWidget {
  const _PeerTile({required this.uid, required this.chosen, required this.onTap});
  final String uid;
  final bool chosen;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(uid));
    final photo = ref.watch(userProfileProvider(uid)).value?.photoPath;
    return ListTile(
      leading: Avatar(name: name, photoPath: photo, size: 42),
      title: Text(name.isEmpty ? '…' : name),
      trailing: Icon(chosen ? Icons.remove_circle_rounded : Icons.radio_button_unchecked_rounded,
          color: chosen ? const Color(0xFFE53935) : Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}