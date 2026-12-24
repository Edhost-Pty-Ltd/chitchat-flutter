import 'package:material_ui/material_ui.dart';

/// Colour tokens. Brand colours come from BrandConfig; these are the neutral
/// and semantic tokens shared by both apps.
abstract final class AppColors {
  // Brand defaults (#0A2463 navy, #3E92CC blue; app.config.js `theme`).
  static const navy = Color(0xFF0A2463);
  static const blue = Color(0xFF3E92CC);

  // Light surfaces.
  static const background = Color(0xFFF5F7FB);
  static const surface = Colors.white;
  static const surfaceAlt = Color(0xFFEEF2F8);
  static const outline = Color(0xFFDCE3EE);
  static const text = Color(0xFF13203A);
  static const textSecondary = Color(0xFF5B6B85);
  static const textFaint = Color(0xFF8C99AE);

  // Dark surfaces.
  static const backgroundDark = Color(0xFF0B1220);
  static const surfaceDark = Color(0xFF131C2E);
  static const surfaceAltDark = Color(0xFF1B2640);
  static const outlineDark = Color(0xFF26324B);
  static const textDark = Color(0xFFE8EDF6);
  static const textSecondaryDark = Color(0xFF9AA8C0);

  // Semantic.
  static const success = Color(0xFF22C55E); // online dot, RN COLORS.green
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFE84343); // missed calls, RN COLORS.missed
  static const read = Color(0xFF3E92CC); // read ticks

  // Chat.
  static const bubbleIncoming = Colors.white;
  static const bubbleIncomingDark = Color(0xFF1B2640);
  static const chatBackground = Color(0xFFEFF3F9);
  static const chatBackgroundDark = Color(0xFF0E1626);
}
