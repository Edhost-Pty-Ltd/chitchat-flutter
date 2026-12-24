import 'app/bootstrap.dart';
import 'flavors.dart';

/// Default entry point. Business is the default variant, as in the React Native
/// app (APP_VARIANT falls back to 'business'). Prefer the explicit entry points:
///   flutter run --flavor business  -t lib/main_business.dart
///   flutter run --flavor messenger -t lib/main_messenger.dart
///
/// Web has no flavors: `flutter run -d chrome` (or `flutter build web`), no
/// --flavor. The web app is "ChitChat" and takes the features of the phone
/// app that links it by QR code (bootstrap.dart _bootstrapWeb).
void main() => bootstrap(Flavor.business);
