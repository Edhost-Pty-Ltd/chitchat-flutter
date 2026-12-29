import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/data_saver/data_saver.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../chats/providers/chat_wallpaper_store.dart';
import '../domain/chat_background.dart';
import '../providers/personalisation_providers.dart';
import '../widgets/chat_background_view.dart';

/// Preset, animated and photo backgrounds. With a [chatId] it changes that
/// chat only; without, every chat.
class ChatBackgroundScreen extends ConsumerWidget {
  const ChatBackgroundScreen({super.key, this.chatId});
  final String? chatId;

  String get _scope => chatId ?? ChatBackgroundController.global;

  Future<void> _pick(BuildContext context, WidgetRef ref, String id) async {
    // One background per scope: a preset replaces any photo.
    await ref.read(chatWallpapersProvider.notifier).reset(chatId ?? ChatWallpapers.all);
    await ref.read(chatBackgroundProvider.notifier).set(_scope, id);
  }

  Future<void> _photo(BuildContext context, WidgetRef ref) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    if (x == null) return;
    await ref.read(chatWallpapersProvider.notifier).set(chatId ?? ChatWallpapers.all, File(x.path));
    if (context.mounted) showSnack(context, 'Photo set as background');
  }

  Future<void> _reset(WidgetRef ref) async {
    await ref.read(chatWallpapersProvider.notifier).reset(chatId ?? ChatWallpapers.all);
    await ref.read(chatBackgroundProvider.notifier).clear(_scope);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bgs = ref.watch(chatBackgroundProvider);
    final photos = ref.watch(chatWallpapersProvider);
    final current = chatId == null ? bgs.global : bgs.perChat[chatId];
    final hasPhoto = photos.containsKey(chatId ?? ChatWallpapers.all);
    final saver = ref.watch(dataSaverProvider.select((s) => s.ultra));
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(chatId == null ? 'Chat backgrounds' : 'Chat background')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Gap.xl),
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose a photo'),
            subtitle: hasPhoto ? const Text('A photo is in use') : null,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _photo(context, ref),
          ),
          if (current != null || hasPhoto)
            ListTile(
              leading: const Icon(Icons.restart_alt_rounded),
              title: const Text('Back to the default'),
              onTap: () => _reset(ref),
            ),
          for (final (title, kind) in const [
            ('Colours', BackgroundKind.solid),
            ('Gradients', BackgroundKind.gradient),
            ('Patterns', BackgroundKind.pattern),
            ('Animated', BackgroundKind.animated),
          ]) ...[
            SectionHeader(title),
            if (kind == BackgroundKind.animated)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
                child: Text(
                  saver || MediaQuery.disableAnimationsOf(context)
                      ? 'Motion is off because Reduce motion or the data saver is on. These show as still pictures.'
                      : 'Slow, gentle motion. It pauses when the chat is not on screen.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
              child: GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.62,
                children: [
                  for (final p in BackgroundPreset.ofKind(kind))
                    _Tile(
                      key: ValueKey('bg-${p.id}'),
                      preset: p,
                      selected: current == p.id && !hasPhoto,
                      dim: bgs.dim,
                      onTap: () => _pick(context, ref, p.id),
                    ),
                ],
              ),
            ),
          ],
          const SectionHeader('Dark mode dimming'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
            child: Row(
              children: [
                const Icon(Icons.brightness_low_rounded, size: 20),
                Expanded(
                  child: Slider(
                    value: bgs.dim,
                    max: 0.7,
                    divisions: 14,
                    label: '${(bgs.dim / 0.7 * 100).round()}%',
                    onChanged: (v) => ref.read(chatBackgroundProvider.notifier).setDim(v),
                  ),
                ),
                const Icon(Icons.brightness_2_rounded, size: 20),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
            child: Text(
              'Makes backgrounds and photos darker so they are easier on the eyes. Only used in dark mode.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.preset, required this.selected, required this.dim, required this.onTap});
  final BackgroundPreset preset;
  final bool selected;
  final double dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: preset.name,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? scheme.primary : scheme.outline, width: selected ? 2.5 : 0.8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Thumbnails stay still, even for animated presets.
                ChatBackgroundView(preset: preset, dim: dim, forceStill: true),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    color: Colors.black45,
                    child: Text(preset.name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
                if (selected) const Positioned(top: 6, right: 6, child: CircleAvatar(radius: 10, child: Icon(Icons.check_rounded, size: 14))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
