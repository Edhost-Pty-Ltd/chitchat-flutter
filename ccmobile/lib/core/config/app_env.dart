/// Build-time endpoints (override with --dart-define).
abstract final class AppEnv {
  /// The existing Django face service (react-native/face_recognition_feat),
  /// same host as the RN app's EXPO_PUBLIC_FACE_API_URL. CloudFront sends
  /// /api/face/* to Django. Staging: https://d3hmkdjwnkopls.cloudfront.net
  static const faceApiUrl = String.fromEnvironment('FACE_API_URL', defaultValue: 'https://d3v29n52uoj0h2.cloudfront.net');

  /// Tenor (Google) API key for the GIF picker. Build with
  /// `--dart-define=TENOR_API_KEY=...`; without it the GIF tab says GIFs are
  /// not set up yet. Create one at https://developers.google.com/tenor.
  static const tenorApiKey = String.fromEnvironment('TENOR_API_KEY');
}
