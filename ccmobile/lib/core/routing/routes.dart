import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Route paths in one place (deep links: `chitchat://join/<code>`, `chitchat://meet/<id>`).
abstract final class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';

  /// "Continue with this number" / "Use different contact" (RN QuickSignIn).
  static const start = '/start';
  static const signIn = '/sign-in';
  static const otp = '/verify';
  static const otpCode = '/otp-code';
  static const setupProfile = '/setup-profile';

  /// Login face check after the OTP (RN FaceEnrollment, recovery mode).
  static const face = '/face-verification';

  /// New device shows its QR / code to be linked as a companion.
  static const linkThisDevice = '/link-device';

  // Tabs.
  static const chats = '/chats';
  static const updates = '/updates';
  static const calls = '/calls';
  static const calendar = '/calendar';
  static const dashboard = '/dashboard';
  static const settings = '/you';

  // Detail screens.
  static String chat(String chatId) => '/chat/$chatId';
  static String chatInfo(String chatId) => '/chat/$chatId/info';
  static String chatMedia(String chatId) => '/chat/$chatId/media';
  static String chatImport(String chatId) => '/chat/$chatId/import';
  static String user(String uid) => '/user/$uid';
  static String joinGroup(String code) => '/join/$code';
  static String callLink(String code) => '/calllink/$code';
  static String meeting(String id) => '/meeting/$id';
  static String call(String callId) => '/call/$callId';
  static const newChat = '/new-chat';
  static const newGroup = '/new-group';
  static const contacts = '/contacts';
  static const forward = '/forward';
  static const statusComposer = '/updates/new';
  static const myStatuses = '/updates/mine';
  static String statusViewer(String ownerUid, {String? startStatusId}) {
    if (startStatusId != null) {
      return '/updates/view/$ownerUid?statusId=$startStatusId';
    }
    return '/updates/view/$ownerUid';
  }

  static const newMeeting = '/calendar/new';
  static const editProfile = '/you/profile';
  static const profileStyle = '/you/profile/style';
  static const account = '/you/account';
  static const changeNumber = '/you/account/change-number';
  static const privacy = '/you/privacy';
  static const blocked = '/you/privacy/blocked';
  static const encryption = '/you/privacy/encryption';
  static const dataPermissions = '/you/privacy/data';
  static const securityActivity = '/you/security-activity';
  static const twoStep = '/you/account/two-step';
  static const recovery = '/you/account/recovery';
  static const businessVerification = '/business/verification';
  static const notifications = '/you/notifications';
  static const appearance = '/you/appearance';
  static const themeGallery = '/you/appearance/themes';
  static const chatStyle = '/you/appearance/chat-style';
  static const chatBackgrounds = '/you/appearance/backgrounds';
  static const appIcon = '/you/appearance/app-icon';
  static const notificationSounds = '/you/notifications/sounds';
  static String chatTheme(String chatId) => '/chat/$chatId/theme';
  static String chatBackground(String chatId) => '/chat/$chatId/background';
  static String chatSound(String chatId) => '/chat/$chatId/sound';
  static const storage = '/you/storage';
  static const usage = '/you/usage';
  static const chatHistory = '/you/chat-history';
  static const starred = '/you/starred';

  /// Starred messages of one chat only (from its info screen).
  static String starredIn(String chatId) => '/you/starred?chat=$chatId';
  static const about = '/you/about';
  static const whatsNew = '/you/whats-new';
  static const linkedDevices = '/you/linked-devices';
  static const appSecurity = '/you/security';
  static const subscription = '/you/subscription';
  static const checkout = '/checkout';
  static String checkoutFor({
    required String sellerId,
    required String chatId,
  }) => '/checkout?seller=$sellerId&chat=$chatId';
  static String orderTracking(String orderId) => '/orders/$orderId';
  static const businessProfile = '/business/profile';
  static const catalog = '/business/catalog';
  static const broadcasts = '/business/broadcasts';
  static String broadcast(String id) => '/business/broadcasts/$id';
  static const labels = '/business/labels';
  static const archived = '/chats/archived';
}

/// The app's router. Overridden in bootstrap() with `buildAppRouter`, so
/// services (calls, push) can navigate without importing every screen.
final goRouterProvider = Provider<GoRouter>(
  (ref) => throw UnimplementedError('goRouterProvider must be overridden'),
);
