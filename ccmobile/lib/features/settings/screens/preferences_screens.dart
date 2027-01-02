import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/accent_palettes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_mode.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../calls/data/call_data_mode.dart';
import 'data_saver_widgets.dart';
import '../../profile/data/profile_repository.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/chat_media_cache.dart';
import '../../../core/storage/app_image_cache.dart';

/// Settings > Notifications. The functions read these flags before pushing
/// (messages.service.ts, firestore.triggers.ts). Calls always ring.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mySettingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: AsyncValueView(
        value: settings,
        onRetry: () => ref.invalidate(mySettingsProvider),
        data: (s) {
          final n = s.notifications;
          Future<void> save(NotificationPrefs next) async {
            try {
              await ref
                  .read(profileRepositoryProvider)
                  .updateNotifications(ref.read(currentUidProvider)!, next);
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          NotificationPrefs copy({
            bool? messages,
            bool? groups,
            bool? statusReactions,
            bool? showPreview,
          }) => n.copyWith(
            messages: messages,
            groups: groups,
            statusReactions: statusReactions,
            showPreview: showPreview,
          );

          return ListView(
            children: [
              const SectionHeader('MESSAGES'),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.chat_bubble_outline),
                title: const Text('Message notifications'),
                subtitle: Text(n.messages ? 'Enabled' : 'Disabled'),
                value: n.messages,
                onChanged: (v) => save(copy(messages: v)),
              ),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.group_outlined),
                title: const Text('Group notifications'),
                subtitle: Text(n.groups ? 'Enabled' : 'Disabled'),
                value: n.groups,
                onChanged: (v) => save(copy(groups: v)),
              ),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.visibility_outlined),
                title: const Text('Show preview'),
                subtitle: const Text('Show message text in notifications'),
                value: n.showPreview,
                onChanged: (v) => save(copy(showPreview: v)),
              ),
              const SectionHeader('STATUS'),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.favorite_border),
                title: const Text('Status reactions'),
                subtitle: const Text('When someone likes your status'),
                value: n.statusReactions,
                onChanged: (v) => save(copy(statusReactions: v)),
              ),
              const SectionHeader('SOUND'),
              ListTile(
                leading: const Icon(Icons.library_music_outlined),
                title: const Text('Notification sounds and ringtone'),
                subtitle: const Text(
                  'Pick sounds for messages, groups and calls',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push(Routes.notificationSounds),
              ),
              ListTile(
                leading: const Icon(Icons.music_note_outlined),
                title: const Text('Sound, vibration and ringtone'),
                subtitle: Text(
                  PlatformInfo.isAndroid
                      ? 'Set per category in Android settings'
                      : 'Set in iPhone Settings > Notifications',
                ),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: openAppSettings,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Settings > Appearance: light (default), dark, or follow the system.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: RadioGroup<ThemeMode>(
        groupValue: mode,
        onChanged: (v) =>
            v == null ? null : ref.read(themeModeProvider.notifier).set(v),
        child: ListView(
          children: [
            const SectionHeader('THEME'),
            const RadioListTile.adaptive(
              value: ThemeMode.light,
              title: Text('Light'),
              secondary: Icon(Icons.light_mode_outlined),
            ),
            const RadioListTile.adaptive(
              value: ThemeMode.dark,
              title: Text('Dark'),
              secondary: Icon(Icons.dark_mode_outlined),
            ),
            const RadioListTile.adaptive(
              value: ThemeMode.system,
              title: Text('System default'),
              subtitle: Text('Match your phone setting'),
              secondary: Icon(Icons.settings_suggest_outlined),
            ),
            const SectionHeader('PERSONALISE'),
            _NavTile(
              Icons.palette_outlined,
              'Colour theme',
              ref.watch(accentPaletteProvider)?.name ?? 'Classic',
              Routes.themeGallery,
            ),
            _NavTile(
              Icons.chat_bubble_outline_rounded,
              'Chat style',
              'Bubble colours, corners and text size',
              Routes.chatStyle,
            ),
            _NavTile(
              Icons.wallpaper_rounded,
              'Chat backgrounds',
              'Colours, patterns, animated and photos',
              Routes.chatBackgrounds,
            ),
            if (PlatformInfo.isIOS || PlatformInfo.isAndroid)
              _NavTile(
                Icons.apps_rounded,
                'App icon',
                'Change the icon on your home screen',
                Routes.appIcon,
              ),
          ],
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile(this.icon, this.title, this.subtitle, this.route);
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => context.push(route),
  );
}

final _storageUsageProvider = FutureProvider.autoDispose<int>((ref) async {
  Future<int> size(Directory d) async {
    if (!await d.exists()) return 0;
    var total = 0;
    await for (final e in d.list(recursive: true, followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  return size(await MediaService.downloadsDir());
});

/// Settings > Storage: space used by downloaded documents and the image cache.
class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(_storageUsageProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Storage and data')),
      body: AsyncValueView(
        value: usage,
        onRetry: () => ref.invalidate(_storageUsageProvider),
        data: (u) => ListView(
          children: [
            // Mobile data: the master switch, what saved, auto-download, upload quality.
            const DataSavedCard(),
            const UltraSaverCard(),
            const AutoDownloadSection(),
            const UploadQualitySection(),
            ListTile(
              leading: const Icon(Icons.data_usage_rounded),
              title: const Text('My ChitChat usage'),
              subtitle: const Text('What this phone sent, received and stores'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(Routes.usage),
            ),
            sectionLabel(context, 'STORAGE ON THIS PHONE'),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Downloaded documents'),
              subtitle: Text(fileSizeLabel(u)),
              trailing: TextButton(
                onPressed: u == 0
                    ? null
                    : () async {
                        final dir = await MediaService.downloadsDir();
                        if (await dir.exists()) {
                          await dir.delete(recursive: true);
                        }
                        ref.invalidate(_storageUsageProvider);
                      },
                child: const Text('Clear'),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Cached photos and videos'),
              subtitle: const Text(
                'They are downloaded again when you open them',
              ),
              trailing: TextButton(
                onPressed: () async {
                  // Only the media caches: temp files may belong to uploads in progress.
                  await DefaultCacheManager().emptyCache();
                  await appImageCache.emptyCache();
                  await ChatMediaCache.instance.clear();
                  PaintingBinding.instance.imageCache.clear();
                  if (context.mounted) showSnack(context, 'Cache cleared');
                },
                child: const Text('Clear'),
              ),
            ),
            // Video calls: how much data they use.
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 4, Gap.lg, 4),
              child: Text(
                'VIDEO CALLS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            RadioGroup<CallDataMode>(
              groupValue: ref.watch(callDataModeProvider),
              onChanged: (m) {
                if (m != null) ref.read(callDataModeProvider.notifier).set(m);
              },
              child: Column(
                children: [
                  for (final m in CallDataMode.values)
                    RadioListTile<CallDataMode>(
                      value: m,
                      title: Text(m.label),
                      subtitle: Text(m.detail),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, 4),
              child: Text(
                'Applies from the next call. Voice calls use very little data either way.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // Noise suppression, echo cancellation, auto-gain.
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 4, Gap.lg, 4),
              child: Text(
                'CALL AUDIO',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            Builder(
              builder: (ctx) {
                final noise = ref.watch(callNoiseSettingsProvider);
                void update(CallNoiseSettings v) =>
                    ref.read(callNoiseSettingsProvider.notifier).set(v);
                return Column(
                  children: [
                    SwitchListTile.adaptive(
                      value: noise.noiseSuppression,
                      onChanged: (v) => update(
                        CallNoiseSettings(
                          noiseSuppression: v,
                          echoCancellation: noise.echoCancellation,
                          autoGain: noise.autoGain,
                          highPass: noise.highPass,
                        ),
                      ),
                      title: const Text('Noise suppression'),
                      subtitle: const Text(
                        'Filter background noise during calls',
                      ),
                    ),
                    SwitchListTile.adaptive(
                      value: noise.echoCancellation,
                      onChanged: (v) => update(
                        CallNoiseSettings(
                          noiseSuppression: noise.noiseSuppression,
                          echoCancellation: v,
                          autoGain: noise.autoGain,
                          highPass: noise.highPass,
                        ),
                      ),
                      title: const Text('Echo cancellation'),
                      subtitle: const Text(
                        'Prevent your speaker from feeding back into the mic',
                      ),
                    ),
                    SwitchListTile.adaptive(
                      value: noise.autoGain,
                      onChanged: (v) => update(
                        CallNoiseSettings(
                          noiseSuppression: noise.noiseSuppression,
                          echoCancellation: noise.echoCancellation,
                          autoGain: v,
                          highPass: noise.highPass,
                        ),
                      ),
                      title: const Text('Auto adjust volume'),
                      subtitle: const Text(
                        'Keep your voice level even when you move',
                      ),
                    ),
                    SwitchListTile.adaptive(
                      value: noise.highPass,
                      onChanged: (v) => update(
                        CallNoiseSettings(
                          noiseSuppression: noise.noiseSuppression,
                          echoCancellation: noise.echoCancellation,
                          autoGain: noise.autoGain,
                          highPass: v,
                        ),
                      ),
                      title: const Text('High-pass filter'),
                      subtitle: const Text(
                        'Cut low-frequency rumble, e.g. from a desk or fan',
                      ),
                    ),
                  ],
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, 4),
              child: Text(
                'These apply from the next call. All are on by default.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(Gap.lg),
              child: Text(
                'Messages and media stay on our servers for 72 hours. Clearing here only frees space on this phone. '
                'To keep your chats longer, turn on Settings > Chat history.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final _packageInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);

/// Settings > About.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final info = ref.watch(_packageInfoProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                brand.logoAsset,
                width: 96,
                height: 96,
                fit: BoxFit.cover,
              ),
            ),
          ),
          Gap.h12,
          Text(
            brand.appName,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (info != null)
            Text(
              'Version ${info.version} (${info.buildNumber})',
              textAlign: TextAlign.center,
            ),
          Gap.h24,
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Terms of Service'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => launchUrl(
              Uri.parse(brand.termsUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.shield_outlined),
            title: const Text('Privacy Policy'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => launchUrl(
              Uri.parse(brand.privacyUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.article_outlined),
            title: const Text('Open-source licences'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: brand.appName,
              applicationVersion: info?.version,
            ),
          ),
        ],
      ),
    );
  }
}
