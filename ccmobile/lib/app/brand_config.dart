import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../flavors.dart';
import 'feature_flags.dart';

/// Which of the two apps this binary is.
enum AppVariant {
  business,
  messenger;

  Flavor toFlavor() => switch (this) {
        AppVariant.business => Flavor.business,
        AppVariant.messenger => Flavor.messenger,
      };
}

/// Everything that differs between ChitChat and ChitChat Business. Widgets read
/// this through [brandProvider]; they never test the flavor themselves.
/// A new white-label app is one more [BrandConfig] plus a flavor in
/// flavorizr.yaml.
@immutable
class BrandConfig {
  const BrandConfig({
    required this.variant,
    required this.appName,
    required this.androidApplicationId,
    required this.iosBundleId,
    required this.primary,
    required this.accent,
    required this.logoAsset,
    required this.splashAsset,
    required this.features,
    required this.welcomeFeatures,
    required this.inviteMessage,
    required this.supportUrl,
    required this.privacyUrl,
    required this.termsUrl,
    required this.functionsRegion,
  });

  final AppVariant variant;
  final String appName;
  final String androidApplicationId;
  final String iosBundleId;
  final Color primary;
  final Color accent;
  final String logoAsset;
  final String splashAsset;
  final FeatureFlags features;

  /// The three bullet points on the Welcome screen (RN WelcomeScreen).
  final List<({IconData icon, String title, String subtitle})> welcomeFeatures;
  final String inviteMessage;
  final String supportUrl;
  final String privacyUrl;
  final String termsUrl;

  /// Region the Cloud Functions are deployed to (functions FUNCTIONS_REGION).
  final String functionsRegion;

  bool get isBusiness => variant == AppVariant.business;

  /// The value the backend stores as `registeredApp` / `app`.
  String get appKey => variant.name;

  /// Bump when the terms text changes; users accept again.
  static const termsVersion = '2026-12';

  static const _region = String.fromEnvironment('FUNCTIONS_REGION', defaultValue: 'africa-south1');

  static final business = BrandConfig(
    variant: AppVariant.business,
    appName: 'ChitChat Business',
    androidApplicationId: 'com.edhost.chitchatbusiness',
    iosBundleId: 'com.edhost.ChitChatBusiness',
    primary: const Color(0xFF0A2463),
    accent: const Color(0xFF3E92CC),
    logoAsset: 'assets/branding/business/logo.png',
    splashAsset: 'assets/branding/business/splash.png',
    features: FeatureFlags.business,
    welcomeFeatures: const [
      (icon: Icons.storefront_outlined, title: 'Talk to customers', subtitle: 'One inbox for every customer conversation'),
      (icon: Icons.shopping_bag_outlined, title: 'Catalog & orders', subtitle: 'Share products and take orders in chat'),
      (icon: Icons.video_call_outlined, title: 'Calls & meetings', subtitle: 'Voice, video and scheduled meetings'),
    ],
    // RN utils/inviteUnregistered.ts BUSINESS_INVITE.
    inviteMessage: "I'm using ChitChat Business — join me here and let's connect!\nhttps://www.chitchatbusiness.com",
    supportUrl: 'https://chit-chat-67a7f.web.app/support.html',
    privacyUrl: 'https://chit-chat-67a7f.web.app/privacy.html',
    termsUrl: 'https://chit-chat-67a7f.web.app/terms.html',
    functionsRegion: _region,
  );

  static final messenger = BrandConfig(
    variant: AppVariant.messenger,
    appName: 'ChitChat',
    androidApplicationId: 'com.edhost.chitchat',
    iosBundleId: 'com.edhost.chitchat.app',
    primary: const Color(0xFF0A2463),
    accent: const Color(0xFF3E92CC),
    logoAsset: 'assets/branding/messenger/logo.png',
    splashAsset: 'assets/branding/messenger/splash.png',
    features: FeatureFlags.messenger,
    welcomeFeatures: const [
      (icon: Icons.lock_outline, title: 'Private messaging', subtitle: 'Chats with the people you know'),
      (icon: Icons.call_outlined, title: 'Voice & video calls', subtitle: 'Crystal clear, wherever they are'),
      (icon: Icons.amp_stories_outlined, title: 'Status updates', subtitle: 'Share moments that last 24 hours'),
    ],
    // RN utils/inviteContact.ts INVITE_MESSAGE (both store links).
    inviteMessage: "I'm using ChitChat — download it here and let's chat!\n"
        'Android: https://play.google.com/store/apps/details?id=com.edhost.chitchat\n'
        'iPhone: https://apps.apple.com/za/app/chitchat-messanger/id6792782604',
    supportUrl: 'https://chit-chat-67a7f.web.app/support.html',
    privacyUrl: 'https://chit-chat-67a7f.web.app/privacy.html',
    termsUrl: 'https://chit-chat-67a7f.web.app/terms.html',
    functionsRegion: _region,
  );

  /// The web app: always named "ChitChat" with the ChitChat logo, but with
  /// the features of whichever app linked it (the phone that scanned the QR
  /// code), so a Business owner gets Business tools in the browser.
  static BrandConfig forWeb(AppVariant variant) => switch (variant) {
        AppVariant.business => webBusiness,
        AppVariant.messenger => webMessenger,
      };

  static final webBusiness = business._asWeb();
  static final webMessenger = messenger._asWeb();

  BrandConfig _asWeb() => BrandConfig(
        variant: variant,
        appName: 'ChitChat',
        androidApplicationId: androidApplicationId,
        iosBundleId: iosBundleId,
        primary: primary,
        accent: accent,
        logoAsset: messenger.logoAsset,
        splashAsset: messenger.splashAsset,
        features: features,
        welcomeFeatures: const [
          (icon: Icons.qr_code_scanner_rounded, title: 'Link with your phone', subtitle: 'Scan the code with ChitChat or ChitChat Business'),
          (icon: Icons.forum_outlined, title: 'All your chats', subtitle: 'The same chats, contacts and calls as on your phone'),
          (icon: Icons.computer_rounded, title: 'Made for your computer', subtitle: 'Type on a full keyboard, on a bigger screen'),
        ],
        inviteMessage: inviteMessage,
        supportUrl: supportUrl,
        privacyUrl: privacyUrl,
        termsUrl: termsUrl,
        functionsRegion: functionsRegion,
      );

  static BrandConfig forFlavor(Flavor flavor) => switch (flavor) {
        Flavor.business => business,
        Flavor.messenger => messenger,
      };

  static final _all = [business, messenger];

  /// The brand whose bundle ID / application ID matches the one the OS
  /// reports, case-insensitively, or null if none do.
  ///
  /// This is what the app runs as, regardless of which Dart entry point was
  /// compiled. An Xcode archive always builds `lib/main.dart` (which hard-codes
  /// business), so without this the messenger app would wear the right icon
  /// and name but behave as business inside. Matching on the real bundle ID
  /// fixes that.
  static BrandConfig? forPackageId(String id) {
    final wanted = id.toLowerCase();
    for (final b in _all) {
      if (b.iosBundleId.toLowerCase() == wanted || b.androidApplicationId.toLowerCase() == wanted) {
        return b;
      }
    }
    return null;
  }
}

/// Overridden in bootstrap() with the running flavor's config.
final brandProvider = Provider<BrandConfig>((ref) => throw UnimplementedError('brandProvider must be overridden'));
