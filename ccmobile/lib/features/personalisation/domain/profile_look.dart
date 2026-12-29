import 'package:material_ui/material_ui.dart';

/// Animated frame around a profile photo.
enum ProfileEffect {
  none('None'),
  aurora('Aurora'),
  pulse('Pulse'),
  orbit('Orbit'),
  sparkle('Sparkle');

  const ProfileEffect(this.label);
  final String label;

  static ProfileEffect byName(Object? v) => values.asNameMap()[v] ?? none;
}

/// A header colour or gradient for the profile page.
@immutable
class ProfileTheme {
  const ProfileTheme(this.id, this.name, this.colors);
  final String id;
  final String name;
  final List<Color> colors;

  LinearGradient get gradient => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors);

  static const all = [
    ProfileTheme('ocean', 'Ocean', [Color(0xFF0B5FA5), Color(0xFF38A3E8)]),
    ProfileTheme('emerald', 'Emerald', [Color(0xFF0B7A4B), Color(0xFF34C98A)]),
    ProfileTheme('sunset', 'Sunset', [Color(0xFFDB2777), Color(0xFFFB923C)]),
    ProfileTheme('rose', 'Rose', [Color(0xFFBE185D), Color(0xFFF9A8D4)]),
    ProfileTheme('violet', 'Violet', [Color(0xFF4C1D95), Color(0xFFA78BFA)]),
    ProfileTheme('graphite', 'Graphite', [Color(0xFF111827), Color(0xFF6B7280)]),
    ProfileTheme('gold', 'Gold', [Color(0xFF92400E), Color(0xFFF5B82E)]),
    ProfileTheme('midnight', 'Midnight', [Color(0xFF0F172A), Color(0xFF4F46E5)]),
  ];

  static ProfileTheme? byId(String? id) {
    for (final t in all) {
      if (t.id == id) return t;
    }
    return null;
  }
}

/// Public profile styling stored on users/{uid}.look (readable by everyone
/// who can read the profile; firestore.rules validates the keys).
@immutable
class ProfileLook {
  const ProfileLook({this.effect = ProfileEffect.none, this.themeId, this.avatarVideoPath});
  final ProfileEffect effect;
  final String? themeId;

  /// Storage path of a muted loop of at most 5 seconds (avatars/uid/...).
  final String? avatarVideoPath;

  static const none = ProfileLook();

  ProfileTheme? get theme => ProfileTheme.byId(themeId);
  bool get isPlain => effect == ProfileEffect.none && theme == null && avatarVideoPath == null;

  ProfileLook copyWith({ProfileEffect? effect, Object? themeId = _keep, Object? avatarVideoPath = _keep}) => ProfileLook(
        effect: effect ?? this.effect,
        themeId: identical(themeId, _keep) ? this.themeId : themeId as String?,
        avatarVideoPath: identical(avatarVideoPath, _keep) ? this.avatarVideoPath : avatarVideoPath as String?,
      );
  static const _keep = Object();

  factory ProfileLook.fromMap(Object? m) {
    if (m is! Map) return none;
    return ProfileLook(
      effect: ProfileEffect.byName(m['effect']),
      themeId: ProfileTheme.byId(m['theme'] as String?)?.id,
      avatarVideoPath: m['video'] is String && (m['video'] as String).isNotEmpty ? m['video'] as String : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'effect': effect.name,
        'theme': themeId,
        'video': avatarVideoPath,
      };

  @override
  bool operator ==(Object other) => other is ProfileLook && other.effect == effect && other.themeId == themeId && other.avatarVideoPath == avatarVideoPath;

  @override
  int get hashCode => Object.hash(effect, themeId, avatarVideoPath);
}
