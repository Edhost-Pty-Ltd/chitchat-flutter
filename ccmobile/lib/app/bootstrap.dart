import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import '../core/data_saver/data_saver.dart';
import '../core/data_saver/usage_meter.dart';
import '../core/firebase/firebase_providers.dart';
import '../core/firebase/functions_api.dart' show functionsEmulatorOrigin;
import '../core/platform/platform_info.dart';
import '../core/routing/routes.dart';
import '../core/storage/local_db.dart';
import '../core/storage/local_prefs.dart';
import '../features/notifications/services/push_service.dart';
import '../features/security/data/security_repository.dart';
import '../flavors.dart';
import 'app.dart';
import 'brand_config.dart';
import 'router.dart';

/// Run against the Firebase Emulator Suite (project demo-chitchat) with
/// `--dart-define=USE_EMULATOR=true`. Add `--dart-define=EMULATOR_HOST=<mac-ip>`
/// for a physical phone; Android emulators reach the Mac at 10.0.2.2.
const _useEmulator = bool.fromEnvironment('USE_EMULATOR');
const _emulatorHost = String.fromEnvironment('EMULATOR_HOST');

/// The flavor to run as: the one whose bundle ID matches what the OS reports,
/// falling back to the compiled [fallback] if the ID is unknown or can't be
/// read (e.g. a platform without package info).
Future<Flavor> _resolveFlavor(Flavor fallback) async {
  try {
    final id = (await PackageInfo.fromPlatform()).packageName;
    final brand = BrandConfig.forPackageId(id);
    if (brand != null) return brand.variant.toFlavor();
  } catch (_) {
    // Package info unavailable: keep the compiled flavor.
  }
  return fallback;
}

/// Shared start-up for every flavor; `main_<flavor>.dart` calls it.
///
/// Firebase is initialised from the flavor's native config files, so no
/// `firebase_options.dart` is needed:
///   Android: `android/app/src/<flavor>/google-services.json`
///   iOS:     `ios/Runner/<flavor>/GoogleService-Info.plist` (copied at build time)
/// Both point at the chitchatbusiness-880ce project, like the React Native app.
/// Firebase web app "ChitChat" (Firebase console → Project settings → Your
/// apps). These values are public by design; access is governed by the
/// security rules and the functions.
const _webFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyCI0JKu1z1VqiDo3y7iVRrkmkAEAs-8SVk',
  appId: '1:600971982253:web:dd538d6ce55373234e5d24',
  messagingSenderId: '600971982253',
  projectId: 'chitchatbusiness-880ce',
  authDomain: 'chitchatbusiness-880ce.firebaseapp.com',
  storageBucket: 'chitchatbusiness-880ce.firebasestorage.app',
  databaseURL: 'https://chitchatbusiness-880ce-default-rtdb.europe-west1.firebasedatabase.app',
  measurementId: 'G-DWGL2S7E98',
);

/// macOS: the native Apple Firebase SDK only accepts an Apple app ID
/// (`1:…:ios:…`), not the web one, and aborts the app otherwise. This is the
/// Mac app's own Firebase registration ("ChitChat Desktop (macOS)",
/// macos/Runner/GoogleService-Info.plist); its bundle ID matches
/// macos/Runner/Configs/AppInfo.xcconfig and the "ChitChat Desktop" App Store
/// listing. Windows and Linux use the web options, which their SDK accepts.
const _macosFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyCb4ZKFGyH6olIB_zq-lmUbwrJGmNJOKv0',
  appId: '1:600971982253:ios:c532b4f0ac0dca664e5d24',
  messagingSenderId: '600971982253',
  projectId: 'chitchatbusiness-880ce',
  storageBucket: 'chitchatbusiness-880ce.firebasestorage.app',
  databaseURL: 'https://chitchatbusiness-880ce-default-rtdb.europe-west1.firebasedatabase.app',
  iosBundleId: 'com.edhost.chitchat.desktop',
);

/// The app the web was last linked to (prefs), so a reload opens as that app
/// before the sign-in token has been read.
const _webVariantKey = 'web_app_variant';

AppVariant _variantOf(String? v) =>
    v == 'business' ? AppVariant.business : AppVariant.messenger;

Future<void> bootstrap(Flavor flavor) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Web and desktop have no per-flavor native Firebase config files (and no
  // App Check, Crashlytics or background pushes), so they start with explicit
  // options instead; the app variant comes from the signed-in account.
  if (PlatformInfo.isDesktop) await _setUpDesktopWindow();
  if (kIsWeb || PlatformInfo.isDesktop) return _bootstrapWeb();
  // The compiled entry point (`main_<flavor>.dart`) is only a fallback. The
  // app it really is comes from the bundle ID the OS reports, so an Xcode
  // archive, which always builds `lib/main.dart`, still runs as the right
  // flavor instead of the one hard-coded there.
  final resolved = await _resolveFlavor(flavor);
  F.appFlavor = resolved;
  await Firebase.initializeApp();

  // AppCheck: protects Cloud Functions and Realtime Database from abuse.
  // In debug, use a debug token (see README); in release, Play Integrity (Android)
  // and DeviceCheck (iOS) attest that the request comes from your genuine app.
  await FirebaseAppCheck.instance.activate(
    providerAndroid: kDebugMode
        ? AndroidDebugProvider()
        : AndroidPlayIntegrityProvider(),
    providerApple: kDebugMode
        ? AppleDebugProvider()
        : AppleDeviceCheckProvider(),
  );

  // Crash reporting: off in debug and on the emulators so local errors stay local.
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(
    !kDebugMode && !_useEmulator,
  );
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    crashlytics.recordFlutterFatalError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };

  // Data pushes (incoming calls) while the app is in the background or closed.
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);

  final brand = BrandConfig.forFlavor(resolved);
  final dataApp = _useEmulator
      ? await _connectEmulators(brand)
      : Firebase.app();
  // Firestore's own offline cache (on by default on phones; 100 MB max).
  // Must be set before the first Firestore call.
  FirebaseFirestore.instanceFor(
    app: dataApp,
    databaseId: kFirestoreDatabaseId,
  ).settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: 104857600,
  ); // 100 MB (maximum allowed)
  final prefs = await SharedPreferences.getInstance();
  // Data saver choices and the usage meter, ready before the first frame.
  DataSaver.instance.init(prefs);
  UsageMeter.init(prefs);
  const secureStorage = FlutterSecureStorage();
  // Chats, messages and profiles from the last session, for instant and
  // offline first paint (core/storage/local_db.dart).
  final localDb = await LocalDb.open();
  // Liquid glass shaders, so the tab bar shows full glass on its first frame.
  await LiquidGlass.precache().catchError((_) {});
  // After an update from the React Native app: keep "Continue with <number>".
    await LocalPrefs(prefs).importLegacyNumbers();
  

  runApp(
    ProviderScope(
      overrides: [
        brandProvider.overrideWithValue(brand),
        firebaseAppProvider.overrideWithValue(dataApp),
        sharedPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(localDb),
        securityRepositoryProvider.overrideWithValue(
          SecurityRepository(secureStorage: secureStorage, prefs: prefs),
        ),
        goRouterProvider.overrideWith(buildAppRouter),
      ],
      child: const ChitChatApp(),
    ),
  );
}

/// A separate Firebase app for project demo-chitchat, so emulator traffic can
/// never reach the production project the default app's config points at.
Future<FirebaseApp> _connectEmulators(BrandConfig brand) async {
  const project = 'demo-chitchat';
  final host = _emulatorHost.isNotEmpty
      ? _emulatorHost
      : (PlatformInfo.isAndroid ? '10.0.2.2' : 'localhost');
  // The web app has no native config to copy ids from.
  final real = Firebase.app().options;
  final app = await Firebase.initializeApp(
    name: 'emulator',
    options: FirebaseOptions(
      apiKey: 'demo-key',
      appId: real.appId,
      messagingSenderId: real.messagingSenderId,
      projectId: project,
      storageBucket: '$project.appspot.com',
      databaseURL: 'http://$host:9000?ns=$project-default-rtdb',
      iosBundleId: kIsWeb ? null : real.iosBundleId,
      authDomain: kIsWeb ? real.authDomain : null,
    ),
  );
  await FirebaseAuth.instanceFor(app: app).useAuthEmulator(host, 9099);
  FirebaseFirestore.instanceFor(
    app: app,
    databaseId: kFirestoreDatabaseId,
  ).useFirestoreEmulator(host, 8080);
  FirebaseDatabase.instanceFor(app: app).useDatabaseEmulator(host, 9000);
  await FirebaseStorage.instanceFor(app: app).useStorageEmulator(host, 9199);
  FirebaseFunctions.instanceFor(
    app: app,
    region: brand.functionsRegion,
  ).useFunctionsEmulator(host, 5001);
  // Windows / Linux call functions over HTTPS (functions_api.dart).
  functionsEmulatorOrigin = 'http://$host:5001';
  debugPrint('[bootstrap] Using Firebase emulators ($project) on $host');
  return app;
}

/// The web app. There are no flavors on the web: `flutter run -d chrome` and
/// `flutter build web` build lib/main.dart, and the compiled flavor is ignored.
/// The browser is "ChitChat"; its features follow the app of the phone that
/// linked it (the `app` claim of the companion sign-in, see
/// functions/src/devices/devices.service.ts getDeviceLink).
Future<void> _bootstrapWeb() async {
  await Firebase.initializeApp(
    options: defaultTargetPlatform == TargetPlatform.macOS && !kIsWeb
        ? _macosFirebaseOptions
        : _webFirebaseOptions,
  );
  final prefs = await SharedPreferences.getInstance();
  // Data saver choices and the usage meter, ready before the first frame.
  DataSaver.instance.init(prefs);
  UsageMeter.init(prefs);
  final stored = _variantOf(prefs.getString(_webVariantKey));
  F.appFlavor = stored.toFlavor();
  final dataApp = _useEmulator
      ? await _connectEmulators(BrandConfig.forWeb(stored))
      : Firebase.app();
  // Firestore keeps its cache in IndexedDB on the web.
  FirebaseFirestore.instanceFor(
    app: dataApp,
    databaseId: kFirestoreDatabaseId,
  ).settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: 104857600,
  );
  final localDb = await LocalDb.open(); // stores nothing on the web

  runApp(
    ProviderScope(
      overrides: [
        brandProvider.overrideWith((ref) {
          final claimed = ref.watch(sessionClaimsProvider).value?.app;
          if (claimed == 'business' || claimed == 'messenger') {
            if (prefs.getString(_webVariantKey) != claimed) {
              prefs.setString(_webVariantKey, claimed!);
            }
            return BrandConfig.forWeb(_variantOf(claimed));
          }
          return BrandConfig.forWeb(
            _variantOf(prefs.getString(_webVariantKey)),
          );
        }),
        firebaseAppProvider.overrideWithValue(dataApp),
        sharedPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(localDb),
        // App lock (PIN): also on the web and desktop, or the lock guard throws.
        securityRepositoryProvider.overrideWithValue(
          SecurityRepository(secureStorage: const FlutterSecureStorage(), prefs: prefs),
        ),
        goRouterProvider.overrideWith(buildAppRouter),
      ],
      child: const ChitChatApp(),
    ),
  );
}

/// macOS, Windows, Linux: a desktop-sized window (like WhatsApp Desktop),
/// centred, with a minimum size the two-pane layout still fits in.
Future<void> _setUpDesktopWindow() async {
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    size: Size(1180, 780),
    minimumSize: Size(760, 560),
    center: true,
    title: 'ChitChat',
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}
