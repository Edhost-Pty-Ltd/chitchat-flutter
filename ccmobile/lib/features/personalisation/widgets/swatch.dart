import 'package:material_ui/material_ui.dart';
import '../../../core/theme/accent_palettes.dart';

/// A round colour (or two-colour gradient) choice with a label and a tick
/// when selected. Used by the theme, bubble and profile pickers.
class SwatchChoice extends StatelessWidget {
  const SwatchChoice({super.key, required this.label, required this.selected, required this.onTap, required this.colors, this.size = 52});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final List<Color> colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          width: size + 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: size,
                height: size,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2.5),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: colors.length > 1 ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors) : null,
                    color: colors.first,
                    border: Border.all(color: scheme.outline, width: 0.6),
                  ),
                  child: selected ? Icon(Icons.check_rounded, color: readableOn(colors.first), size: 22) : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
