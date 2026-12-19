import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as legacy_l10n;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/firebase/firebase_providers.dart';
import '../core/routing/routes.dart';
import '../core/widgets/dialogs.dart';
import '../features/auth/providers/session_actions.dart';
import '../features/devices/data/linked_devices_repository.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_mode.dart';
import '../core/widgets/call_banner.dart';
import '../features/auth/providers/session.dart';
import '../features/calendar/data/meeting_repository.dart';
import '../features/calls/providers/call_controller.dart';
import '../features/calls/services/incoming_calls.dart';
import '../features/chats/data/presence_service.dart';
import '../features/notifications/services/push_service.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/profile/domain/user_profile.dart';
import 'brand_config.dart';
import '../features/chats/services/delivery_receipts.dart';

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
    ref.read(incomingCallWatcherProvider).start();
    // Second tick while the app is open on any screen.
    ref.read(deliveryReceiptsProvider).start();
    ref.listenManual(
      sessionProvider,
      (_, next) => _onSession(next),
      fireImmediately: true,
    );
    // Last-seen privacy can change while signed in.
    ref.listenManual(mySettingsProvider, (_, next) {
      final session = ref.read(sessionProvider);
      if (session is SignedIn &&
          next.hasValue &&
          !ref.read(isCompanionProvider)) {
        ref
            .read(presenceServiceProvider)
            .start(
              session.profile.uid,
              hideLastSeen: next.value!.privacy.lastSeen == PrivacyLevel.nobody,
            );
      }
    });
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
        final hideLastSeen =
            ref.read(mySettingsProvider).value?.privacy.lastSeen ==
            PrivacyLevel.nobody;
        ref
            .read(presenceServiceProvider)
            .start(uid, hideLastSeen: hideLastSeen);
      }
      if (_startedFor != uid) {
        _startedFor = uid;
        ref.read(pushServiceProvider).registerDevice(uid).catchError((_) {});
        ref
            .read(linkedDevicesRepositoryProvider)
            .registerThisDevice()
            .catchError((_) {});
        ref.read(callControllerProvider.notifier).resumeAcceptedCall();
        if (companion && claims?.deviceId != null) {
          _guardCompanion(uid, claims!.deviceId!);
        }
      }
    } else if (session is SignedOut) {
      _startedFor = null;
      _companionGuard?.cancel();
      _companionGuard = null;
    }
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
    return MaterialApp.router(
      title: brand.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(brand),
      darkTheme: AppTheme.dark(brand),
      themeMode: mode,
      routerConfig: router,
      scaffoldMessengerKey: rootMessengerKey,
      // A live call keeps a banner above every route (pip); tapping it
      // reopens the full call screen.
      builder: (context, child) => ActiveCallFrame(child: child ?? const SizedBox.shrink()),
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        // Packages still built on package:flutter/material (the face
        // liveness camera from animated_face_detection) look up that
        // library's MaterialLocalizations, a different class from
        // material_ui's. Without this their pages throw
        // "No MaterialLocalizations found".
        // ignore: deprecated_member_use
        legacy_l10n.GlobalMaterialLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
    );
  }
}
