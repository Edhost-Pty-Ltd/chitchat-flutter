import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/data/profile_repository.dart';
import '../domain/notification_sound.dart';

/// Picks sounds for messages, groups and calls. With a [chatId] it sets the
/// sound for that chat only.
class NotificationSoundsScreen extends ConsumerStatefulWidget {
  const NotificationSoundsScreen({super.key, this.chatId});
  final String? chatId;

  @override
  ConsumerState<NotificationSoundsScreen> createState() => _NotificationSoundsScreenState();
}

class _NotificationSoundsScreenState extends ConsumerState<NotificationSoundsScreen> {
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _preview(AppSound s) async {
    try {
      await _player.stop();
      await _player.setAsset(s.asset);
      await _player.play();
    } catch (_) {
      // A preview that cannot play is not worth an error.
    }
  }

  Future<void> _save(NotificationPrefs next) async {
    try {
      await ref.read(profileRepositoryProvider).updateNotifications(ref.read(currentUidProvider)!, next);
      // The incoming-call screen runs on this phone, so it reads a local copy.
      final prefs = ref.read(sharedPrefsProvider);
      final call = next.callSound;
      await (call == null ? prefs.remove(kCallSoundPref) : prefs.setString(kCallSoundPref, call));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(mySettingsProvider);
    final chatId = widget.chatId;
    return Scaffold(
      appBar: AppBar(title: Text(chatId == null ? 'Sounds' : 'Notification sound')),
      body: AsyncValueView(
        value: settings,
        onRetry: () => ref.invalidate(mySettingsProvider),
        data: (s) {
          final n = s.notifications;
          Widget group(String title, String? current, List<AppSound> sounds, ValueChanged<String?> onPick, {String defaultLabel = 'Phone default'}) {
            return RadioGroup<String?>(
              groupValue: current,
              onChanged: (v) {
                onPick(v);
                final picked = AppSound.byId(v);
                if (picked != null) _preview(picked);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title),
                  RadioListTile<String?>(value: null, title: Text(defaultLabel)),
                  for (final snd in sounds)
                    RadioListTile<String?>(
                      key: ValueKey('sound-${snd.id}'),
                      value: snd.id,
                      title: Text(snd.name),
                      secondary: IconButton(
                        tooltip: 'Play ${snd.name}',
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        onPressed: () => _preview(snd),
                      ),
                    ),
                ],
              ),
            );
          }

          if (chatId != null) {
            return ListView(
              children: [
                group(
                  'This chat',
                  n.chatSounds[chatId],
                  AppSound.messages,
                  (v) => _save(n.copyWith(chatSounds: v == null ? ({...n.chatSounds}..remove(chatId)) : {...n.chatSounds, chatId: v})),
                  defaultLabel: 'Use my default',
                ),
                const _Note(),
              ],
            );
          }
          return ListView(
            children: [
              group('Messages', n.messageSound, AppSound.messages, (v) => _save(n.copyWith(messageSound: v))),
              group('Groups', n.groupSound, AppSound.messages, (v) => _save(n.copyWith(groupSound: v))),
              group('Calls', n.callSound, AppSound.ringtones, (v) => _save(n.copyWith(callSound: v))),
              const _Note(),
            ],
          );
        },
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        'Sounds play when a notification arrives. Silent or muted chats stay silent, and your phone\'s volume and Do not disturb settings still apply.',
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
