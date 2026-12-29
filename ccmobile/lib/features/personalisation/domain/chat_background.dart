import 'package:material_ui/material_ui.dart';

enum BackgroundKind { solid, gradient, pattern, animated }

enum PatternKind { dots, waves, grid, diamonds }

enum AnimatedKind { aurora, bubbles, stars, waves }

/// A built-in chat background, drawn at runtime (no image assets).
@immutable
class BackgroundPreset {
  const BackgroundPreset({
    required this.id,
    required this.name,
    required this.kind,
    required this.colors,
    this.pattern,
    this.animated,
  });
  final String id;
  final String name;
  final BackgroundKind kind;

  /// Solid: one colour. Gradient / pattern / animated: base colours.
  final List<Color> colors;
  final PatternKind? pattern;
  final AnimatedKind? animated;

  bool get isAnimated => kind == BackgroundKind.animated;

  static const all = <BackgroundPreset>[
    // Solid
    BackgroundPreset(id: 'solid_paper', name: 'Paper', kind: BackgroundKind.solid, colors: [Color(0xFFF4F1EA)]),
    BackgroundPreset(id: 'solid_mist', name: 'Mist', kind: BackgroundKind.solid, colors: [Color(0xFFE6EEF7)]),
    BackgroundPreset(id: 'solid_sage', name: 'Sage', kind: BackgroundKind.solid, colors: [Color(0xFFDDEBDD)]),
    BackgroundPreset(id: 'solid_blush', name: 'Blush', kind: BackgroundKind.solid, colors: [Color(0xFFF7E1E6)]),
    BackgroundPreset(id: 'solid_ink', name: 'Ink', kind: BackgroundKind.solid, colors: [Color(0xFF0E1726)]),
    BackgroundPreset(id: 'solid_charcoal', name: 'Charcoal', kind: BackgroundKind.solid, colors: [Color(0xFF1E2229)]),
    // Gradients
    BackgroundPreset(id: 'grad_dawn', name: 'Dawn', kind: BackgroundKind.gradient, colors: [Color(0xFFFFE3D1), Color(0xFFE9D5FF)]),
    BackgroundPreset(id: 'grad_lagoon', name: 'Lagoon', kind: BackgroundKind.gradient, colors: [Color(0xFFCFF3F0), Color(0xFFC7D9FF)]),
    BackgroundPreset(id: 'grad_meadow', name: 'Meadow', kind: BackgroundKind.gradient, colors: [Color(0xFFE3F5C8), Color(0xFFB9E6D3)]),
    BackgroundPreset(id: 'grad_dusk', name: 'Dusk', kind: BackgroundKind.gradient, colors: [Color(0xFF3B2F6B), Color(0xFF8A4F7D)]),
    BackgroundPreset(id: 'grad_deepsea', name: 'Deep sea', kind: BackgroundKind.gradient, colors: [Color(0xFF0B2545), Color(0xFF13596B)]),
    BackgroundPreset(id: 'grad_ember', name: 'Ember', kind: BackgroundKind.gradient, colors: [Color(0xFF3A1C1C), Color(0xFF7A3B2E)]),
    // Patterns (base colour, ink colour)
    BackgroundPreset(id: 'pat_dots', name: 'Dots', kind: BackgroundKind.pattern, colors: [Color(0xFFF1F4F8), Color(0xFF7A8BA3)], pattern: PatternKind.dots),
    BackgroundPreset(id: 'pat_waves', name: 'Waves', kind: BackgroundKind.pattern, colors: [Color(0xFFEAF4F4), Color(0xFF3E8E8E)], pattern: PatternKind.waves),
    BackgroundPreset(id: 'pat_grid', name: 'Grid', kind: BackgroundKind.pattern, colors: [Color(0xFFF6F2E9), Color(0xFF9A8A66)], pattern: PatternKind.grid),
    BackgroundPreset(id: 'pat_diamonds', name: 'Diamonds', kind: BackgroundKind.pattern, colors: [Color(0xFF16213A), Color(0xFF8FA8E0)], pattern: PatternKind.diamonds),
    // Animated (two base colours + accents are in the painter)
    BackgroundPreset(id: 'anim_aurora', name: 'Aurora', kind: BackgroundKind.animated, colors: [Color(0xFF0B1B3A), Color(0xFF2DD4BF), Color(0xFF8B5CF6)], animated: AnimatedKind.aurora),
    BackgroundPreset(id: 'anim_bubbles', name: 'Bubbles', kind: BackgroundKind.animated, colors: [Color(0xFFD7ECFF), Color(0xFF5AA9F0)], animated: AnimatedKind.bubbles),
    BackgroundPreset(id: 'anim_stars', name: 'Starfield', kind: BackgroundKind.animated, colors: [Color(0xFF070B1A), Color(0xFFFFFFFF)], animated: AnimatedKind.stars),
    BackgroundPreset(id: 'anim_waves', name: 'Tide', kind: BackgroundKind.animated, colors: [Color(0xFFE2F1FA), Color(0xFF3B9AD6)], animated: AnimatedKind.waves),
  ];

  static BackgroundPreset? byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  static Iterable<BackgroundPreset> ofKind(BackgroundKind k) => all.where((p) => p.kind == k);
}
