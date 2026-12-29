import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/app_icon_service.dart';

/// Settings > Appearance > App icon (phones only).
class AppIconScreen extends ConsumerStatefulWidget {
  const AppIconScreen({super.key});

  @override
  ConsumerState<AppIconScreen> createState() => _AppIconScreenState();
}

class _AppIconScreenState extends ConsumerState<AppIconScreen> {
  static const _service = AppIconService();
  String? _current;
  bool _supported = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ok = await _service.supported();
    final cur = ok ? await _service.current() : 'default';
    if (mounted) {
      setState(() {
        _supported = ok;
        _current = cur;
      });
    }
  }

  Future<void> _pick(String id) async {
    try {
      await _service.set(id);
      if (mounted) setState(() => _current = id);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = ref.watch(brandProvider).isBusiness ? 'business' : 'messenger';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('App icon')),
      body: !_supported
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Changing the app icon is not available on this device.', textAlign: TextAlign.center),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(Gap.lg),
              children: [
                Text(
                  'Choose how the app looks on your home screen.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: Gap.lg),
                for (final c in AppIconChoice.all)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _IconTile(
                      key: ValueKey('icon-${c.id}'),
                      choice: c,
                      asset: 'assets/icons/app_icon_${flavor}_${c.id}.png',
                      selected: _current == c.id,
                      onTap: _current == null ? null : () => _pick(c.id),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({super.key, required this.choice, required this.asset, required this.selected, required this.onTap});
  final AppIconChoice choice;
  final String asset;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? theme.colorScheme.primary : theme.colorScheme.outline, width: selected ? 2 : 0.8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(asset, width: 60, height: 60, fit: BoxFit.cover),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(choice.name, style: theme.textTheme.titleMedium),
                    Text(choice.note, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
