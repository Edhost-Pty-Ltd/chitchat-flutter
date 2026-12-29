import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/data_saver/data_saver.dart';
import '../../../core/data_saver/usage_meter.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';

/// Parts of Settings > Storage and data that deal with mobile data costs.

TextStyle _caption(BuildContext context) => TextStyle(fontSize: 12.5, height: 1.35, color: Theme.of(context).colorScheme.onSurfaceVariant);

Widget sectionLabel(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, 18, Gap.lg, 6),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, letterSpacing: 0.8),
      ),
    );

/// "Data saved this month: 1.5 GB", at the top of Storage and data.
class DataSavedCard extends StatelessWidget {
  const DataSavedCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: UsageMeter.instance,
      builder: (context, _) {
        final m = UsageMeter.instance.current;
        final saved = m.totalSaved;
        return Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.xl),
              onTap: () => context.push(Routes.usage),
              child: Ink(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.xl),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F9F6E), Color(0xFF0B7A8C)],
                  ),
                ),
                padding: const EdgeInsets.all(Gap.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Ionicons.leafOutline, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Data saved this month', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                      ),
                      Icon(Icons.chevron_right_rounded, color: Colors.white.withValues(alpha: 0.8)),
                    ]),
                    const SizedBox(height: 10),
                    Text(
                      dataSizeLabel(saved),
                      style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800, height: 1.1),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      saved == 0
                          ? 'Photos, videos and calls that use less data will show up here.'
                          : [
                              if (m.savedByCompression > 0) 'Smaller uploads ${dataSizeLabel(m.savedByCompression)}',
                              if (m.savedBySkippedDownloads > 0) 'Downloads waiting for a tap ${dataSizeLabel(m.savedBySkippedDownloads)}',
                              if (m.savedByCalls > 0) 'Calls about ${dataSizeLabel(m.savedByCalls)}',
                            ].join('  ·  '),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.5, height: 1.35),
                    ),
                    const SizedBox(height: 4),
                    Text('Measured on this phone. Call savings are estimates.',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The master switch: "Use the least possible data".
class UltraSaverCard extends ConsumerWidget {
  const UltraSaverCard({super.key});

  static const effects = [
    'Photos are sent smaller, videos are made smaller',
    'Nothing downloads by itself on mobile data',
    'Videos and documents download on Wi-Fi only',
    'Only small previews show until you tap',
    'Statuses are not loaded ahead on mobile data',
    'Chat history and contacts sync on Wi-Fi only',
    'Video calls use the data saver, voice calls a lower bitrate',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final on = ref.watch(dataSaverProvider.select((s) => s.ultra));
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: on ? scheme.primaryContainer.withValues(alpha: 0.55) : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(Radii.xl),
          border: Border.all(color: on ? scheme.primary.withValues(alpha: 0.5) : Colors.transparent, width: 1.2),
        ),
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.sm, Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Ionicons.speedometerOutline, color: on ? scheme.primary : scheme.onSurfaceVariant),
              title: const Text('Use the least possible data', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('One switch for markets where data is expensive'),
              value: on,
              onChanged: (v) => ref.read(dataSaverProvider.notifier).setUltra(v),
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: on ? CrossFadeState.showFirst : CrossFadeState.showSecond,
              secondChild: const SizedBox(width: double.infinity),
              firstChild: Padding(
                padding: const EdgeInsets.only(right: Gap.md, top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final e in effects)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(Icons.check_rounded, size: 16, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text(e, style: _caption(context))),
                        ]),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Auto-download media: Photos, Audio, Videos, Documents.
class AutoDownloadSection extends ConsumerWidget {
  const AutoDownloadSection({super.key});

  static const _rows = [
    (MediaKind.photo, 'Photos', Ionicons.imageOutline),
    (MediaKind.audio, 'Audio', Ionicons.micOutline),
    (MediaKind.video, 'Videos', Ionicons.videocamOutline),
    (MediaKind.document, 'Documents', Ionicons.documentOutline),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(dataSaverProvider);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionLabel(context, 'AUTO-DOWNLOAD MEDIA'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
          child: Container(
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(Radii.lg)),
            child: Column(children: [
              for (var i = 0; i < _rows.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 56, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                _row(context, ref, s, _rows[i].$1, _rows[i].$2, _rows[i].$3),
              ],
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, 8, Gap.lg, 0),
          child: Text(
            'What does not download by itself shows a "tap to download" tile with its size. '
            'Photos and videos you send are always shown.',
            style: _caption(context),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, DataSaverSettings s, MediaKind kind, String label, IconData icon) {
    final chosen = s.policyFor(kind);
    final effective = s.effectivePolicy(kind);
    final capped = effective != chosen;
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: capped ? const Text('Wi-Fi only while the least-data switch is on') : null,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(effective.label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13.5)),
        const Icon(Icons.chevron_right_rounded),
      ]),
      onTap: () => _pick(context, ref, kind, label, chosen),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, MediaKind kind, String label, AutoDownload current) {
    return showAppSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.sm),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Download $label automatically', style: Theme.of(ctx).textTheme.titleMedium),
              ),
            ),
            RadioGroup<AutoDownload>(
              groupValue: current,
              onChanged: (v) {
                if (v == null) return;
                ref.read(dataSaverProvider.notifier).setAuto(kind, v);
                Navigator.of(ctx).pop();
              },
              child: Column(children: [
                for (final p in AutoDownload.values) RadioListTile<AutoDownload>(value: p, title: Text(p.label)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Photo upload quality: Standard or HD.
class UploadQualitySection extends ConsumerWidget {
  const UploadQualitySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(dataSaverProvider);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionLabel(context, 'MEDIA UPLOAD QUALITY'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
          child: Container(
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(Radii.lg)),
            child: RadioGroup<UploadQuality>(
              groupValue: s.photoQuality,
              onChanged: (q) {
                if (q != null && !s.ultra) ref.read(dataSaverProvider.notifier).setPhotoQuality(q);
              },
              child: Column(children: [
                for (final q in UploadQuality.values)
                  RadioListTile<UploadQuality>(
                    value: q,
                    enabled: !s.ultra,
                    title: Text(q.label),
                    subtitle: Text(q.detail),
                  ),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, 8, Gap.lg, 0),
          child: Text(
            s.ultra
                ? 'The least-data switch is on: photos are sent at 1280 px and videos at 480p. Tap HD on a photo or video before sending to override it once.'
                : 'Standard sends photos at 1600 px and videos at 720p. HD keeps photos at up to 4096 px. '
                    'You can also tap HD on one photo or video before you send it.',
            style: _caption(context),
          ),
        ),
      ],
    );
  }
}
