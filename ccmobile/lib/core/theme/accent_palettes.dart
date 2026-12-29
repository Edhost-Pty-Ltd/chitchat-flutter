import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../storage/local_prefs.dart';

/// Text/icon colour that stays readable on [bg]: white or near-black,
/// whichever has the higher contrast ratio.
Color readableOn(Color bg) {
  const dark = Color(0xFF111827);
  final l = bg.computeLuminance() + 0.05;
  final withWhite = 1.05 / l;
  final withDark = l / (dark.computeLuminance() + 0.05);
  return withDark > withWhite ? dark : Colors.white;
}

/// The app's brand pair, exposed on the theme so widgets that tint with the
/// brand (chat bubbles) follow the chosen accent theme.
@immutable
class BrandColors extends ThemeExtension<BrandColors> {
  const BrandColors({required this.primary, required this.accent});
  final Color primary;
  final Color accent;

  @override
  BrandColors copyWith({Color? primary, Color? accent}) => BrandColors(primary: primary ?? this.primary, accent: accent ?? this.accent);

  @override
  BrandColors lerp(BrandColors? other, double t) =>
      other == null ? this : BrandColors(primary: Color.lerp(primary, other.primary, t)!, accent: Color.lerp(accent, other.accent, t)!);
}

/// One curated accent theme. [primary] is the strong colour (light mode),
/// [accent] the lighter partner (dark mode and highlights).
@immutable
class AccentPalette {
  const AccentPalette(this.id, this.name, this.primary, this.accent);
  final String id;
  final String name;
  final Color primary;
  final Color accent;

  static const ocean = AccentPalette('ocean', 'Ocean', Color(0xFF0B5FA5), Color(0xFF38A3E8));
  static const emerald = AccentPalette('emerald', 'Emerald', Color(0xFF0B7A4B), Color(0xFF34C98A));
  static const sunset = AccentPalette('sunset', 'Sunset', Color(0xFFC2410C), Color(0xFFFB923C));
  static const rose = AccentPalette('rose', 'Rose', Color(0xFFBE185D), Color(0xFFF472B6));
  static const violet = AccentPalette('violet', 'Violet', Color(0xFF6D28D9), Color(0xFFA78BFA));
  static const graphite = AccentPalette('graphite', 'Graphite', Color(0xFF374151), Color(0xFF9CA3AF));
  static const gold = AccentPalette('gold', 'Gold', Color(0xFF9A6B00), Color(0xFFF5B82E));
  static const midnight = AccentPalette('midnight', 'Midnight', Color(0xFF1E1B4B), Color(0xFF6366F1));

  static const all = [ocean, emerald, sunset, rose, violet, graphite, gold, midnight];

  static AccentPalette? byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// The chosen accent theme, or null for the app's own colours.
class AccentPaletteController extends Notifier<AccentPalette?> {
  static const _key = 'accent_palette';
  @override
  AccentPalette? build() => AccentPalette.byId(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> set(AccentPalette? p) async {
    state = p;
    final prefs = ref.read(sharedPrefsProvider);
    await (p == null ? prefs.remove(_key) : prefs.setString(_key, p.id));
  }
}

final accentPaletteProvider = NotifierProvider<AccentPaletteController, AccentPalette?>(AccentPaletteController.new);
