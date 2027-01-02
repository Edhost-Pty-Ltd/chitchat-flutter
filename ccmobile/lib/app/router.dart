import '../features/settings/screens/usage_screen.dart';
import '../features/personalisation/screens/app_icon_screen.dart';
import '../features/personalisation/screens/profile_style_screen.dart';
import '../features/personalisation/screens/chat_background_screen.dart';
import '../features/personalisation/screens/chat_style_screen.dart';
import '../features/personalisation/screens/notification_sounds_screen.dart';
import '../features/personalisation/screens/theme_gallery_screen.dart';
import '../core/whats_new/whats_new_sheet.dart';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/routing/routes.dart';
import '../core/widgets/state_views.dart';
import '../features/auth/providers/session.dart';
import '../features/auth/screens/otp_screen.dart';
import '../features/auth/screens/phone_screen.dart';
import '../features/auth/screens/profile_setup_screen.dart';
import '../features/auth/screens/quick_sign_in_screen.dart';
import '../features/auth/screens/splash_screen.dart';
import '../features/auth/screens/welcome_screen.dart';
import '../features/business/screens/broadcasts_screen.dart';
import '../features/business/screens/catalog_screen.dart';
import '../features/business/screens/dashboard_screen.dart';
import '../features/business/screens/labels_screen.dart';
import '../features/calendar/screens/calendar_screen.dart';
import '../features/calendar/screens/meeting_screen.dart';
import '../features/calendar/screens/new_meeting_screen.dart';
import '../features/calls/screens/call_screen.dart';
import '../features/calls/screens/calls_screen.dart';
import '../features/chats/screens/chat_info_screen.dart';
import '../features/chats/screens/chat_media_screen.dart';
import '../features/chats/screens/message_import_screen.dart';
import '../features/chats/screens/chat_screen.dart';
import '../features/chats/domain/chat_models.dart';
import '../features/chats/screens/chats_screen.dart';
import '../features/calls/screens/call_link_screen.dart';
import '../features/chats/screens/join_group_screen.dart';
import '../features/chats/screens/new_group_screen.dart';
import '../features/contacts/screens/new_chat_screen.dart';
import '../features/devices/screens/link_this_device_screen.dart';
import '../features/devices/screens/linked_devices_screen.dart';
import '../features/face/screens/face_verification_screen.dart';
import '../features/profile/screens/edit_profile_screen.dart';
import '../features/profile/screens/user_profile_screen.dart';
import '../features/settings/screens/account_screen.dart';
import '../features/settings/screens/preferences_screens.dart';
import '../features/settings/screens/privacy_screen.dart';
import '../features/settings/screens/chat_history_screen.dart';
import '../features/chats/screens/starred_messages_screen.dart';
import '../features/settings/screens/settings_screen.dart';
import '../features/security/screens/pin_settings_screen.dart';
import '../features/security/screens/two_step_screen.dart';
import '../features/security/screens/security_activity_screen.dart';
import '../features/security/screens/account_recovery_screen.dart';
import '../features/settings/screens/encryption_screen.dart';
import '../features/settings/screens/data_permissions_screen.dart';
import '../features/business/screens/subscription_screen.dart';
import '../features/business/screens/checkout_screen.dart';
import '../features/business/screens/order_tracking_screen.dart';
import '../features/business/domain/cart.dart';
import '../features/status/screens/my_statuses_screen.dart';
import '../features/status/screens/status_composer_screen.dart';
import '../features/status/screens/status_viewer_screen.dart';
import '../features/status/screens/updates_screen.dart';
import '../core/platform/platform_info.dart';
import '../core/widgets/app_sheet.dart';
import '../features/calls/widgets/desktop_call_panel.dart';
import 'brand_config.dart';
import 'home_shell.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

const _authPaths = {
  Routes.welcome,
  Routes.start,
  Routes.signIn,
  Routes.otp,
  Routes.linkThisDevice,
};

/// Re-runs redirects when the session or accepted terms change.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(sessionProvider, (_, _) => notifyListeners());
    ref.listen(termsAcceptedProvider, (_, _) => notifyListeners());
  }
}

/// Maps app-scheme links (`chitchat://join/<code>`, `chitchat://meet/<id>`)
/// and web links (`https://chitchat.app/join/<code>`, `/meet/<id>`) to routes.
String? _deepLink(Uri uri) {
  final segments = [
    if (uri.scheme == 'chitchat' && uri.host.isNotEmpty) uri.host,
    ...uri.pathSegments.where((s) => s.isNotEmpty),
  ];
  if (segments.length == 2 && segments[0] == 'join') {
    return Routes.joinGroup(segments[1]);
  }
  if (segments.length == 2 && segments[0] == 'call') {
    return Routes.callLink(segments[1]);
  }
  // meet/<id> (app links) and meeting/<id> (chitchat-meetings.netlify.app invitations).
  if (segments.length == 2 &&
      (segments[0] == 'meet' || segments[0] == 'meeting')) {
    return Routes.meeting(segments[1]);
  }
  if (segments.length == 2 && segments[0] == 'user') {
    return Routes.user(segments[1]);
  }
  return null;
}

/// The app's GoRouter (installed as goRouterProvider in bootstrap()).
GoRouter buildAppRouter(Ref ref) {
  // watch: on the web the brand changes once a phone links it (the app that
  // scanned decides the tabs and routes). Native brands never change.
  final brand = ref.watch(brandProvider);
  final f = brand.features;
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  GoRoute modal(String path, Widget Function(GoRouterState s) build) => GoRoute(
    path: path,
    parentNavigatorKey: _rootKey,
    builder: (_, s) => build(s),
  );

  final tabs = <HomeTab>[
    if (f.status) HomeTab.updates,
    HomeTab.calls,
    if (f.calendar) HomeTab.calendar,
    HomeTab.chats,
    if (f.dashboard) HomeTab.dashboard,
    HomeTab.you,
  ];

  StatefulShellBranch branch(HomeTab tab) => switch (tab) {
    HomeTab.updates => StatefulShellBranch(
      routes: [
        GoRoute(
          path: Routes.updates,
          builder: (_, _) => const UpdatesScreen(),
          routes: [
            modal('new', (_) => const StatusComposerScreen()),
            modal('mine', (_) => const MyStatusesScreen()),
            modal(
              'view/:owner',
              (s) => StatusViewerScreen(
                ownerUid: s.pathParameters['owner']!,
                startStatusId: s.uri.queryParameters['start'],
                queue:
                    (s.extra as List?)?.whereType<String>().toList() ??
                    const [],
              ),
            ),
          ],
        ),
      ],
    ),
    HomeTab.calls => StatefulShellBranch(
      routes: [
        GoRoute(path: Routes.calls, builder: (_, _) => const CallsScreen()),
      ],
    ),
    HomeTab.calendar => StatefulShellBranch(
      routes: [
        GoRoute(
          path: Routes.calendar,
          builder: (_, _) => const CalendarScreen(),
          routes: [
            // extra (from a group chat): {participants, title, chatId}.
            modal('new', (s) {
              final x = s.extra is Map ? s.extra! as Map : const {};
              return NewMeetingScreen(
                initialParticipants:
                    (x['participants'] as List?)
                        ?.whereType<String>()
                        .toList() ??
                    const [],
                initialTitle: x['title'] as String?,
                chatId: x['chatId'] as String?,
              );
            }),
          ],
        ),
      ],
    ),
    HomeTab.chats => StatefulShellBranch(
      routes: [
        GoRoute(
          path: Routes.chats,
          builder: (_, _) => const ChatsScreen(),
          routes: [
            modal('archived', (_) => const ChatsScreen(archived: true)),
            // A group invite link: a sheet over the chat list.
            GoRoute(
              path: 'join/:code',
              parentNavigatorKey: _rootKey,
              pageBuilder: (c, s) => adaptiveSheetPage(
                c,
                s,
                JoinGroupSheet(code: s.pathParameters['code']!),
              ),
            ),
          ],
        ),
      ],
    ),
    HomeTab.dashboard => StatefulShellBranch(
      routes: [
        GoRoute(
          path: Routes.dashboard,
          builder: (_, _) => const DashboardScreen(),
        ),
      ],
    ),
    HomeTab.you => StatefulShellBranch(
      routes: [
        GoRoute(
          path: Routes.settings,
          builder: (_, _) => const SettingsScreen(),
          routes: [
            modal('profile', (_) => const EditProfileScreen()),
            modal('profile/style', (_) => const ProfileStyleScreen()),
            modal('account', (_) => const AccountScreen()),
            modal('account/change-number', (_) => const ChangeNumberScreen()),
            modal('privacy', (_) => const PrivacyScreen()),
            modal('privacy/blocked', (_) => const BlockedScreen()),
            modal('privacy/encryption', (_) => const EncryptionScreen()),
            modal('privacy/data', (_) => const DataPermissionsScreen()),
            modal('security-activity', (_) => const SecurityActivityScreen()),
            modal('account/two-step', (_) => const TwoStepScreen()),
            modal('account/recovery', (_) => const AccountRecoveryScreen()),
            modal('notifications', (_) => const NotificationsScreen()),
            modal('appearance', (_) => const AppearanceScreen()),
            modal('appearance/themes', (_) => const ThemeGalleryScreen()),
            modal('appearance/chat-style', (_) => const ChatStyleScreen()),
            modal(
              'appearance/backgrounds',
              (_) => const ChatBackgroundScreen(),
            ),
            modal('appearance/app-icon', (_) => const AppIconScreen()),
            modal(
              'notifications/sounds',
              (_) => const NotificationSoundsScreen(),
            ),
            modal('storage', (_) => const StorageScreen()),
            modal('usage', (_) => const MyUsageScreen()),
            modal('chat-history', (_) => const ChatHistoryScreen()),
            modal(
              'starred',
              (s) =>
                  StarredMessagesScreen(chatId: s.uri.queryParameters['chat']),
            ),
            modal('about', (_) => const AboutScreen()),
            modal('whats-new', (_) => const WhatsNewScreen()),
            modal('linked-devices', (_) => const LinkedDevicesScreen()),
            modal('security', (_) => const PinSettingsScreen()),
            modal('subscription', (_) => const SubscriptionScreen()),
          ],
        ),
      ],
    ),
  };

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    debugLogDiagnostics: false,
    redirect: (context, state) {
      final link = _deepLink(state.uri);
      if (link != null && state.uri.scheme.isNotEmpty) return link;

      final session = ref.read(sessionProvider);
      final terms = ref.read(termsAcceptedProvider);
      final loc = state.matchedLocation;
      // Where to continue once the session is ready (deep links at cold start).
      final from = state.uri.queryParameters['from'];
      String resume() =>
          (from != null &&
              from.startsWith('/') &&
              !from.startsWith(Routes.splash))
          ? from
          : Routes.chats;

      switch (session) {
        case SessionLoading() || SessionError():
          if (loc == Routes.splash) return null;
          return Uri(
            path: Routes.splash,
            queryParameters: {'from': state.uri.toString()},
          ).toString();
        case SignedOut():
          // Web and desktop are companions: straight to the QR code, like
          // WhatsApp Desktop. Terms are accepted on the phone that links them.
          if (PlatformInfo.isCompanion) {
            return loc == Routes.linkThisDevice ? null : Routes.linkThisDevice;
          }
          if (!terms) return loc == Routes.welcome ? null : Routes.welcome;
          return _authPaths.contains(loc) ? null : Routes.start;
        case NeedsFace():
          return loc == Routes.face ? null : Routes.face;
        case NeedsProfile():
          return loc == Routes.setupProfile ? null : Routes.setupProfile;
        case SignedIn():
          if (loc == Routes.splash) return resume();
          // Chats is the first page after sign-in and the face check.
          if (_authPaths.contains(loc) ||
              loc == Routes.setupProfile ||
              loc == Routes.face) {
            return Routes.chats;
          }
          return null;
      }
    },
    errorBuilder: (_, s) => Scaffold(
      appBar: AppBar(),
      body: EmptyState(
        icon: Icons.link_off,
        title: 'Page not found',
        message: s.uri.toString(),
      ),
    ),
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: Routes.start, builder: (_, _) => const QuickSignInScreen()),
      GoRoute(
        path: Routes.signIn,
        builder: (_, s) =>
            PhoneScreen(newNumber: s.uri.queryParameters['new'] == '1'),
      ),
      GoRoute(path: Routes.otp, builder: (_, _) => const OtpScreen()),
      GoRoute(
        path: Routes.face,
        builder: (_, _) => const FaceVerificationScreen(),
      ),
      GoRoute(
        path: Routes.linkThisDevice,
        builder: (_, _) => const LinkThisDeviceScreen(),
      ),
      GoRoute(
        path: Routes.setupProfile,
        builder: (_, _) => const ProfileSetupScreen(),
      ),
      StatefulShellRoute(
        builder: (_, _, shell) => shell,
        navigatorContainerBuilder: (_, shell, children) => HomeShell(
          shell: shell,
          tabs: tabs,
          child: AnimatedBranches(
            index: shell.currentIndex,
            children: children,
          ),
        ),
        branches: [for (final t in tabs) branch(t)],
      ),
      // Full-screen pages above the tab bar.
      GoRoute(
        path: '/chat/:chatId',
        builder: (_, s) => ChatScreen(chatId: s.pathParameters['chatId']!),
        routes: [
          GoRoute(
            path: 'info',
            builder: (_, s) =>
                ChatInfoScreen(chatId: s.pathParameters['chatId']!),
          ),
          GoRoute(
            path: 'theme',
            builder: (_, s) =>
                ChatStyleScreen(chatId: s.pathParameters['chatId']!),
          ),
          GoRoute(
            path: 'background',
            builder: (_, s) =>
                ChatBackgroundScreen(chatId: s.pathParameters['chatId']!),
          ),
          GoRoute(
            path: 'sound',
            builder: (_, s) =>
                NotificationSoundsScreen(chatId: s.pathParameters['chatId']!),
          ),
          GoRoute(
            path: 'media',
            builder: (_, s) =>
                ChatMediaScreen(chatId: s.pathParameters['chatId']!),
          ),
          GoRoute(
            path: 'import',
            builder: (_, s) {
              final chatId = s.pathParameters['chatId']!;
              final chat = s.extra as ChatInfo?;
              return chat != null
                  ? MessageImportScreen(chat: chat)
                  : FutureBuilder<ChatInfo?>(
                      future: FirebaseFirestore.instance
                          .doc('chats/$chatId')
                          .get()
                          .then((d) => d.exists ? ChatInfo.fromDoc(d) : null),
                      builder: (_, snap) => snap.hasData && snap.data != null
                          ? MessageImportScreen(chat: snap.data!)
                          : const Scaffold(
                              body: Center(child: CircularProgressIndicator()),
                            ),
                    );
            },
          ),
        ],
      ),
      GoRoute(
        path: '/user/:uid',
        pageBuilder: (c, s) => adaptiveModalPage(
          c,
          s,
          UserProfileScreen(uid: s.pathParameters['uid']!),
        ),
      ),
      GoRoute(
        path: '/join/:code',
        // Links (https://mychitchat.co.za/join/<code>, chitchat://join/<code>)
        // open the invite sheet over the chat list.
        redirect: (_, s) => '${Routes.chats}/join/${s.pathParameters['code']!}',
      ),
      GoRoute(
        path: '/calllink/:code',
        parentNavigatorKey: _rootKey,
        pageBuilder: (c, s) => adaptiveSheetPage(
          c,
          s,
          CallLinkSheet(code: s.pathParameters['code']!),
        ),
      ),
      GoRoute(
        path: '/meet/:id',
        redirect: (_, s) => Routes.meeting(s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/meeting/:id',
        builder: (_, s) => MeetingScreen(meetingId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/call/:callId',
        // Desktop and wide browsers: a floating call window over the app
        // that can be dragged around; phones: the full-screen call.
        pageBuilder: (c, s) {
          final call = CallScreen(callId: s.pathParameters['callId']!);
          if (!usesModalSheets(c)) {
            return MaterialPage(key: s.pageKey, child: call);
          }
          return CustomTransitionPage(
            key: s.pageKey,
            opaque: false,
            barrierColor: Colors.black.withValues(alpha: 0.25),
            transitionDuration: const Duration(milliseconds: 180),
            child: DesktopCallPanel(child: call),
            transitionsBuilder: (_, a, _, child) => FadeTransition(
              opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
              child: ScaleTransition(
                scale: Tween(begin: 0.96, end: 1.0).animate(
                  CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
                ),
                child: child,
              ),
            ),
          );
        },
      ),
      // Desktop: centred modals (WhatsApp for Mac "New chat").
      GoRoute(
        path: Routes.newChat,
        pageBuilder: (c, s) => adaptiveModalPage(c, s, const NewChatScreen()),
      ),
      GoRoute(
        path: Routes.contacts,
        pageBuilder: (c, s) =>
            adaptiveModalPage(c, s, NewChatScreen(callMode: s.extra == 'call')),
      ),
      GoRoute(
        path: Routes.newGroup,
        pageBuilder: (c, s) => adaptiveModalPage(c, s, const NewGroupScreen()),
      ),
      if (brand.isBusiness) ...[
        GoRoute(
          path: Routes.businessProfile,
          builder: (_, _) => const EditProfileScreen(),
        ),
        if (f.catalog)
          GoRoute(
            path: Routes.catalog,
            builder: (_, _) => const CatalogScreen(),
          ),
        if (f.broadcast)
          GoRoute(
            path: Routes.broadcasts,
            builder: (_, _) => const BroadcastsScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) =>
                    BroadcastComposeScreen(listId: s.pathParameters['id']!),
              ),
            ],
          ),
        if (f.chatLabels)
          GoRoute(path: Routes.labels, builder: (_, _) => const LabelsScreen()),
      ],
      // E-commerce flow: checkout + order tracking (available to all flavors via chat context)
      GoRoute(
        path: Routes.checkout,
        builder: (_, s) => CheckoutScreen(
          sellerId: s.uri.queryParameters['seller'],
          chatId: s.uri.queryParameters['chat'],
        ),
      ),
      GoRoute(
        path: '/orders/:orderId',
        builder: (_, s) {
          final order = s.extra as Order?;
          if (order == null) {
            // Fallback: deep-link with no extra — navigate back
            return const Scaffold(body: Center(child: Text('Order not found')));
          }
          return OrderTrackingScreen(order: order);
        },
      ),
    ],
  );
}
