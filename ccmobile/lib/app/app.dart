import 'dart:async';

import '../core/firebase/functions_api.dart';
import '../core/device/device_identity.dart';
import '../core/services/force_logout_service.dart';
import '../core/storage/local_prefs.dart';
import '../features/security/widgets/app_lock_guard.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as legacy_l10n;
import 'package:flutter_inapp_notifications/flutter_inapp_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/firebase/firebase_providers.dart';
import '../core/routing/routes.dart';
import '../core/widgets/dialogs.dart';
import '../features/auth/providers/session_actions.dart';
import '../features/devices/data/linked_devices_repository.dart';
import '../core/theme/accent_palettes.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_mode.dart';
import '../core/widgets/call_banner.dart';
import '../features/auth/providers/session.dart';
import '../features/calendar/data/meeting_repository.dart';
import '../features/calls/providers/call_controller.dart';
import '../features/calls/services/incoming_calls.dart';
import '../features/calls/widgets/floating_call.dart';
import '../features/calendar/data/calendar_chat.dart';
import '../features/auth/data/alerts_chat.dart';
import '../core/widgets/keyboard_swipe_dismiss.dart';
import '../features/business/data/business_plan.dart';
import '../features/chats/data/chat_archive.dart';
import '../features/chats/data/chat_backup.dart';
import '../features/chats/data/presence_service.dart';
import '../features/contacts/data/contacts_repository.dart';
import '../features/notifications/services/in_app_banner_watcher.dart';
import '../features/status/data/status_media_cache.dart';
import '../features/notifications/services/push_service.dart';
import 'brand_config.dart';
import '../core/platform/platform_info.dart';
import '../features/chats/providers/chat_providers.dart' show inboxProvider;
import '../features/chats/widgets/chat_tile.dart' show chatTitle;
import '../features/profile/data/profile_repository.dart'
    show userProfileProvider;
import '../features/sharing/incoming_share.dart';
import '../features/sharing/incoming_share_sheet.dart';
import '../features/chats/services/delivery_receipts.dart';
import '../core/sharing/recipient_ranking_service.dart';
import '../features/chats/data/live_location.dart';
import '../features/chats/data/trip_live_activity.dart';

class ChitChatApp extends ConsumerStatefulWidget {
  const ChitChatApp({super.key});

  @override
  ConsumerState<ChitChatApp> createState() => _ChitChatAppState();
}

class _ChitChatAppState extends ConsumerState<ChitChatApp>
    with WidgetsBindingObserver {
  String? _startedFor;
  StreamSubscription<bool>? _companionGuard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Notification channels, tap handling and CallKit events are needed even
    // before sign-in (a tap on a call notification can cold-start the app).
            ref.read(pushServiceProvider).init();
    // iPhone: trips shared with me on the lock screen (Live Activity).
    ref.read(tripActivityWatcherProvider);
    // Let the other ChitChat app on this phone offer "Continue with" for my
    // numbers too (apps that signed in before this was added).
    unawaited(ref.read(localPrefsProvider).publishKnownNumbers());
    ref.read(incomingCallWatcherProvider).start();
    // Second tick while the app is open on any screen.
    ref.read(deliveryReceiptsProvider).start();
    // In-app banner for new messages, from the same live chat list.
    ref.read(inAppBannerWatcherProvider).start();
    // Statuses download as they are posted, so they open instantly.
    ref.read(statusPrefetcherProvider).start();
    // Android: a video call keeps showing in picture-in-picture outside the app.
    ref.read(callPipProvider).start();
    // The ChitChat Calendar chat, and reminders kept on the server for it.
    ref.read(calendarChatProvider).start();
    // The ChitChat Alerts chat: OTP codes and security notifications.
    ref.read(alertsChatProvider).start();
    ref.read(incomingShareWatcherProvider).start();
    // Keep Android Sharing Shortcuts and iOS donations in sync with the inbox.
    ref.listenManual(shortcutSyncProvider, (_, _) {}, fireImmediately: true);
    ref.listenManual(
      sessionProvider,
      (_, next) => _onSession(next),
      fireImmediately: true,
    );
    // Who sees my last seen and online is kept on the server (presence
    // access lists, functions presence.ts) and enforced by the database rules.
    // Keep meetings synced so this phone schedules their reminders.
    ref.listenManual(meetingsProvider, (_, _) {});
  }

  @override
  void dispose() {
    _companionGuard?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_startedFor == null) return;
    final presence = ref.read(presenceServiceProvider);
    if (state == AppLifecycleState.resumed) {
      presence.setOnline(true);
      unawaited(ref.read(callControllerProvider.notifier).onAppResumed());
      // Contacts added or renamed in the phone book while the app was away.
      ref.read(contactsProvider.notifier).reloadDevice();
      // Chats kept on this phone: save what arrived while it was away.
      unawaited(
        ref.read(chatArchiveProvider).syncAll(_startedFor!).catchError((_) {}),
      );
      _autoBackUp(_startedFor!);
      // "Last active" on the Linked Devices screen (RN updateDeviceLastActive).
      ref
          .read(linkedDevicesRepositoryProvider)
          .touchThisDevice()
          .catchError((_) {});
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      presence.setOnline(false);
    }
  }

  /// Per-account services: presence, this device's push and linked-device
  /// registration, and (on a companion) the removal guard.
  void _onSession(SessionState session) {
    if (session is SignedIn) {
      final uid = session.profile.uid;
      final claims = ref.read(sessionClaimsProvider).value;
      final companion = claims?.isCompanion ?? false;
      // Companions never write presence (RN rule; database.rules.json too).
      if (!companion) {
        ref.read(presenceServiceProvider).start(uid);
        // Who may see my presence, from my privacy settings (once per start;
        // also kept up to date by the functions when settings change).
        unawaited(
          ref
              .read(functionsApiProvider)
              .refreshPresenceAccess()
              .catchError((_) {}),
        );
      }
      if (_startedFor != uid) {
        _startedFor = uid;
        ref.read(pushServiceProvider).registerDevice(uid).catchError((_) {});
        ref
            .read(linkedDevicesRepositoryProvider)
            .registerThisDevice()
            .catchError((_) {});

        // Single-login enforcement watches this phone's push-device row.
        // Companions (web, desktop) have no such row and may not read it;
        // _guardCompanion below signs them out when the phone unlinks them.
        if (!companion) {
          // Load the phone book now: it also syncs the ChitChat contacts to
          // this account's linked computers (contacts_repository.dart).
          ref.read(contactsProvider);
          // Live locations I was sharing before the app closed carry on.
          ref.read(liveLocationSharerProvider).resume(uid).catchError((_) {});
          // Chats kept on this phone: save what arrived while it was closed.
          unawaited(
            ref.read(chatArchiveProvider).syncAll(uid).catchError((_) {}),
          );
          _autoBackUp(uid);
          _donateRecentChats();
          stableDeviceId(ref.read(sharedPrefsProvider))
              .then((deviceId) {
                ref
                    .read(forceLogoutServiceProvider)
                    .startListening(uid, deviceId);
              })
              .catchError((_) {});
        }

        ref.read(callControllerProvider.notifier).resumeAcceptedCall();
        if (companion && claims?.deviceId != null) {
          _guardCompanion(uid, claims!.deviceId!);
        }
      }
    } else if (session is SignedOut) {
      _startedFor = null;
      _companionGuard?.cancel();
      _companionGuard = null;
      // Stop listening for force logout
      ref.read(forceLogoutServiceProvider).stopListening();
      // Clear Android Sharing Shortcuts on sign-out so a different user's
      // conversations don't appear in another account's share sheet.
      clearAndroidShortcuts();
    }
  }

  /// iPhone share sheet people row: the chats used most recently, with
  /// their saved names, numbers and photos (WhatsApp shows these at once).
  void _donateRecentChats() {
    if (!PlatformInfo.isIOS) return;
    unawaited(
      () async {
        await Future<void>.delayed(const Duration(seconds: 4));
        final inbox = await ref.read(inboxProvider.future);
        final recent =
            [...inbox.where((e) => !e.archived && !e.hidden && !e.removed)]
              ..sort(
                (a, b) => (b.updatedAt ?? DateTime(0)).compareTo(
                  a.updatedAt ?? DateTime(0),
                ),
              );
        for (final e in recent.take(10).toList().reversed) {
          if (!mounted) return;
          final t = chatTitle(ref, e);
          final other = e.otherUid;
          await donateConversation(
            conversationId: e.chatId,
            name: t.title,
            isGroup: e.isGroup,
            uid: other,
            phone: other == null
                ? null
                : ref.read(userProfileProvider(other)).value?.phoneNumber,
            avatarPath: t.photoPath,
          );
        }
      }().catchError((_) {}),
    );
  }

  /// Business plans with cloud backup: back the chats up once a day.
  void _autoBackUp(String uid) {
    unawaited(
      () async {
        final plan = await ref.read(myPlanProvider.future);
        if (plan.info.cloudBackup) {
          await ref.read(chatBackupProvider).autoBackUp(uid);
        }
      }().catchError((_) {}),
    );
  }

  /// RN useCompanionLinkGuard: when the primary phone removes this device,
  /// its row disappears (or reading it is refused); sign out and explain.
  void _guardCompanion(String uid, String deviceId) {
    _companionGuard?.cancel();
    var handled = false;
    Future<void> removed() async {
      if (handled) return;
      handled = true;
      _companionGuard?.cancel();
      _companionGuard = null;
      await ref.read(sessionActionsProvider).signOutRemovedCompanion();
      final ctx = ref
          .read(goRouterProvider)
          .routerDelegate
          .navigatorKey
          .currentContext;
      if (ctx != null && ctx.mounted) {
        await showAlert(
          ctx,
          title: 'Device removed',
          message: 'This device was removed from the account by the primary phone. Please sign in again.',
        );
      }
    }

    _companionGuard = ref
        .read(linkedDevicesRepositoryProvider)
        .watchStillLinked(uid, deviceId)
        .listen(
          (linked) {
            if (!linked) removed();
          },
          onError: (Object e) {
            if (e is FirebaseException && e.code == 'permission-denied') {
              removed();
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final router = ref.watch(goRouterProvider);
    final mode = ref.watch(themeModeProvider);
    final palette = ref.watch(accentPaletteProvider);
    return MaterialApp.router(
      title: brand.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(brand, palette: palette),
      darkTheme: AppTheme.dark(brand, palette: palette),
      themeMode: mode,
      routerConfig: router,
      scaffoldMessengerKey: rootMessengerKey,
      // A live call keeps a banner above every route (pip); tapping it
      // reopens the full call screen.
      // Messages while the app is open slide in as the app's own banner
      // (flutter_inapp_notifications, InAppBanner).
      builder: (context, child) => KeyboardSwipeDismiss(
        // Swipe down anywhere closes the keyboard.
        child: AppLockGuard(
          child: ActiveCallFrame(
            child: IncomingShareListener(
              child: InAppNotifications.init()(
                context,
                child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        // Packages still built on package:flutter/material (the face
        // liveness camera) look up that library's MaterialLocalizations,
        // a different class from material_ui's. Without this their pages throw
        // "No MaterialLocalizations found".
        // ignore: deprecated_member_use
        legacy_l10n.GlobalMaterialLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
    );
  }
}
