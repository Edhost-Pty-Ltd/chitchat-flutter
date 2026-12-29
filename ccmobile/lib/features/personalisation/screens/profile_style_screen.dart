import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/providers/session.dart';
import '../../profile/data/profile_repository.dart';
import '../domain/profile_look.dart';
import '../widgets/profile_avatar_stage.dart';
import '../widgets/swatch.dart';

/// Edit profile > Profile style: avatar effect, header colour and a short
/// looping profile video. Shown to other people on your profile page.
class ProfileStyleScreen extends ConsumerWidget {
  const ProfileStyleScreen({super.key});

  static const maxVideoSeconds = 5;
  static const maxVideoBytes = 8 * 1024 * 1024;

  Future<void> _save(BuildContext context, WidgetRef ref, String uid, ProfileLook look) async {
    try {
      await ref.read(profileRepositoryProvider).updateLook(uid, look);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _pickVideo(BuildContext context, WidgetRef ref, String uid, ProfileLook look) async {
    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: maxVideoSeconds));
    if (picked == null || !context.mounted) return;
    final media = ref.read(mediaServiceProvider);
    final repo = ref.read(profileRepositoryProvider);
    final old = look.avatarVideoPath;
    await runWithProgress(context, () async {
      var file = File(picked.path);
      final probe = VideoPlayerController.file(file);
      Duration length;
      try {
        await probe.initialize();
        length = probe.value.duration;
      } finally {
        await probe.dispose();
      }
      if (length > const Duration(seconds: maxVideoSeconds)) {
        if (!VideoEdit.supported) {
          throw const AppException('Choose a clip of 5 seconds or less.');
        }
        // Keep the first 5 seconds, without sound.
        file = await VideoEdit.trim(file.path, Duration.zero, const Duration(seconds: maxVideoSeconds), mute: true);
      } else if (VideoEdit.supported) {
        file = await VideoEdit.trim(file.path, Duration.zero, length, mute: true);
      }
      final up = await media.upload(file, folder: 'avatars/$uid', maxBytes: maxVideoBytes);
      await repo.updateLook(uid, look.copyWith(avatarVideoPath: up.path));
      if (old != null && old != up.path) await media.delete(old);
    }, label: 'Uploading...');
  }

  Future<void> _removeVideo(BuildContext context, WidgetRef ref, String uid, ProfileLook look) async {
    final old = look.avatarVideoPath;
    if (old == null) return;
    await runWithProgress(context, () async {
      await ref.read(profileRepositoryProvider).updateLook(uid, look.copyWith(avatarVideoPath: null));
      await ref.read(mediaServiceProvider).delete(old);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final look = me.look;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile style')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Gap.xl),
        children: [
          // Live preview, as others see the top of your profile.
          Container(
            margin: const EdgeInsets.all(Gap.lg),
            padding: const EdgeInsets.symmetric(vertical: 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: look.theme?.gradient,
              color: look.theme == null ? theme.colorScheme.surface : null,
              border: look.theme == null ? Border.all(color: theme.colorScheme.outline) : null,
            ),
            child: Column(
              children: [
                ProfileAvatarStage(
                  look: look,
                  size: 104,
                  child: Avatar(name: me.bestName, photoPath: me.photoPath, size: 104),
                ),
                const SizedBox(height: 10),
                Text(
                  me.bestName,
                  style: theme.textTheme.titleLarge?.copyWith(color: look.theme == null ? null : Colors.white),
                ),
              ],
            ),
          ),
          const SectionHeader('Photo effect'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in ProfileEffect.values)
                  ChoiceChip(
                    key: ValueKey('effect-${e.name}'),
                    label: Text(e.label),
                    selected: look.effect == e,
                    onSelected: (_) => _save(context, ref, me.uid, look.copyWith(effect: e)),
                  ),
              ],
            ),
          ),
          const SectionHeader('Header colour'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
            child: Wrap(
              alignment: WrapAlignment.start,
              spacing: 10,
              runSpacing: 12,
              children: [
                SwatchChoice(
                  label: 'None',
                  selected: look.theme == null,
                  onTap: () => _save(context, ref, me.uid, look.copyWith(themeId: null)),
                  colors: [theme.colorScheme.surfaceContainerHighest],
                ),
                for (final t in ProfileTheme.all)
                  SwatchChoice(
                    key: ValueKey('ptheme-${t.id}'),
                    label: t.name,
                    selected: look.themeId == t.id,
                    onTap: () => _save(context, ref, me.uid, look.copyWith(themeId: t.id)),
                    colors: t.colors,
                  ),
              ],
            ),
          ),
          const SectionHeader('Animated photo'),
          ListTile(
            leading: const Icon(Icons.motion_photos_on_outlined),
            title: Text(look.avatarVideoPath == null ? 'Add a short video' : 'Change the video'),
            subtitle: const Text('Up to 5 seconds, no sound, plays on a loop on your profile page'),
            onTap: () => _pickVideo(context, ref, me.uid, look),
          ),
          if (look.avatarVideoPath != null)
            ListTile(
              leading: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              title: Text('Remove the video', style: TextStyle(color: theme.colorScheme.error)),
              onTap: () => _removeVideo(context, ref, me.uid, look),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 0),
            child: Text(
              'Chat lists and avatars keep your normal photo. Motion stops when Reduce motion or the data saver is on.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
