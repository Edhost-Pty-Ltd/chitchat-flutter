import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/theme/accent_palettes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/phone_preview.dart';
import '../widgets/swatch.dart';

/// Settings > Appearance > Colour theme: eight curated palettes with a live
/// preview. Applies app-wide on top of light / dark.
class ThemeGalleryScreen extends ConsumerStatefulWidget {
  const ThemeGalleryScreen({super.key});

  @override
  ConsumerState<ThemeGalleryScreen> createState() => _ThemeGalleryScreenState();
}

class _ThemeGalleryScreenState extends ConsumerState<ThemeGalleryScreen> {
  // What the preview shows; null is the app's own colours. Saved on "Apply".
  late AccentPalette? _picked = ref.read(accentPaletteProvider);

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final saved = ref.watch(accentPaletteProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final previewTheme = dark ? AppTheme.dark(brand, palette: _picked) : AppTheme.light(brand, palette: _picked);
    final changed = _picked?.id != saved?.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Colour theme')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.xl),
        children: [
          Theme(data: previewTheme, child: const PhonePreview(height: 320)),
          const SizedBox(height: Gap.lg),
          Text(_picked?.name ?? 'Classic', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Gap.md),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: [
              SwatchChoice(
                key: const ValueKey('palette-classic'),
                label: 'Classic',
                selected: _picked == null,
                onTap: () => setState(() => _picked = null),
                colors: [brand.primary, brand.accent],
              ),
              for (final p in AccentPalette.all)
                SwatchChoice(
                  key: ValueKey('palette-${p.id}'),
                  label: p.name,
                  selected: _picked?.id == p.id,
                  onTap: () => setState(() => _picked = p),
                  colors: [p.primary, p.accent],
                ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          FilledButton(
            onPressed: changed
                ? () async {
                    await ref.read(accentPaletteProvider.notifier).set(_picked);
                    if (context.mounted) Navigator.of(context).maybePop();
                  }
                : null,
            child: const Text('Apply theme'),
          ),
        ],
      ),
    );
  }
}
