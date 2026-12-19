import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../firebase/firebase_providers.dart';

enum ConnectionStatus {
  /// Connected to Firebase.
  online,

  /// Wi-Fi or mobile data is on, but there is no internet (or Firebase is
  /// still reconnecting).
  connecting,

  /// Wi-Fi and mobile data are both off (or flight mode).
  waitingForNetwork,
}

/// Network state for the Chats header (WhatsApp "Connecting..." /
/// "Waiting for connection").
///
/// * A live Firebase socket (`.info/connected`) means online, whatever the
///   phone's network flag says: connectivity_plus can report "none" on iOS
///   while Wi-Fi works (at start-up, after the background), and only fires
///   on changes, so on its own it can leave "Waiting for connection" stuck.
/// * "No network" is only shown after a real internet check fails too.
/// * Network up but no Firebase socket shows "Connecting..." after a short
///   grace period, so brief reconnects do not flicker.
/// * While not online the state is re-checked every few seconds and when the
///   app returns to the foreground.
final connectionStatusProvider = StreamProvider<ConnectionStatus>((ref) {
  final rtdb = ref.watch(realtimeDbProvider);
  final uid = ref.watch(currentUidProvider);
  final out = StreamController<ConnectionStatus>();
  final connectivity = Connectivity();

  var interfaces = true; // what connectivity_plus reports
  var reachable = true; // last internet check
  var connected = false; // Firebase socket
  var disposed = false;
  ConnectionStatus? shown;
  Timer? grace;
  Timer? poll;

  void emit(ConnectionStatus s) {
    if (s == shown || disposed) return;
    shown = s;
    out.add(s);
  }

  late void Function() recheck;

  void update() {
    if (disposed) return;
    grace?.cancel();
    if (connected) {
      poll?.cancel();
      poll = null;
      return emit(ConnectionStatus.online);
    }
    // Keep re-checking until Firebase is back.
    poll ??= Timer.periodic(const Duration(seconds: 5), (_) => recheck());
    if (!interfaces && !reachable) return emit(ConnectionStatus.waitingForNetwork);
    grace = Timer(const Duration(milliseconds: 1500), () => emit(ConnectionStatus.connecting));
  }

  /// A real round trip to the internet (DNS), independent of the flag.
  Future<bool> probe() async {
    try {
      final r = await InternetAddress.lookup('firebase.google.com').timeout(const Duration(seconds: 3));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  bool anyNetwork(List<ConnectivityResult> r) => r.any((c) => c != ConnectivityResult.none);

  recheck = () async {
    try {
      interfaces = anyNetwork(await connectivity.checkConnectivity());
    } catch (_) {}
    reachable = await probe();
    // Reachable internet means a network exists, whatever the flag says.
    if (reachable) interfaces = true;
    update();
  };

  final netSub = connectivity.onConnectivityChanged.listen((r) {
    interfaces = anyNetwork(r);
    if (!interfaces) {
      // Confirm before showing "Waiting for connection".
      recheck();
    } else {
      reachable = true;
      update();
    }
  });

  final connSub = rtdb.ref('.info/connected').onValue.listen((e) {
    connected = e.snapshot.value == true;
    if (connected) {
      interfaces = true;
      reachable = true;
    }
    update();
  }, onError: (_) {});

  // The Realtime Database closes an idle socket (no listeners) after a
  // minute on Android, which would read as "Connecting...". Watching my own
  // tiny presence node keeps it open while the app is in the foreground.
  final keepSub = uid == null ? null : rtdb.ref('presence/$uid').onValue.listen((_) {}, onError: (_) {});

  // Back in the foreground: the flag may have missed changes meanwhile.
  final lifecycle = AppLifecycleListener(onResume: () => recheck());

  ref.onDispose(() {
    disposed = true;
    grace?.cancel();
    poll?.cancel();
    lifecycle.dispose();
    netSub.cancel();
    connSub.cancel();
    keepSub?.cancel();
    out.close();
  });

  recheck();
  return out.stream;
});
