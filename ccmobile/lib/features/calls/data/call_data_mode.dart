import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/data_saver/data_saver.dart';
import '../../../core/storage/local_prefs.dart';

/// Noise suppression, echo cancellation and auto-gain settings for calls.
class CallNoiseSettings {
  const CallNoiseSettings({
    this.noiseSuppression = true,
    this.echoCancellation = true,
    this.autoGain = true,
    this.highPass = false,
  });
  final bool noiseSuppression;
  final bool echoCancellation;
  final bool autoGain;
  final bool highPass;

  static const _key = 'call_noise_v1';
  static const off = CallNoiseSettings(
    noiseSuppression: false,
    echoCancellation: false,
    autoGain: false,
  );
  static const defaults = CallNoiseSettings();

  factory CallNoiseSettings.fromPrefs(SharedPreferences p) {
    final j = p.getString(_key);
    if (j == null) return defaults;
    try {
      final m = jsonDecode(j) as Map<String, dynamic>;
      return CallNoiseSettings(
        noiseSuppression: m['ns'] != false,
        echoCancellation: m['ec'] != false,
        autoGain: m['agc'] != false,
        highPass: m['hpf'] == true,
      );
    } catch (_) {
      return defaults;
    }
  }

  void saveToPrefs(SharedPreferences p) => p.setString(
    _key,
    jsonEncode({
      'ns': noiseSuppression,
      'ec': echoCancellation,
      'agc': autoGain,
      'hpf': highPass,
    }),
  );

  AudioCaptureOptions toCapture() => AudioCaptureOptions(
    noiseSuppression: noiseSuppression,
    echoCancellation: echoCancellation,
    autoGainControl: autoGain,
    highPassFilter: highPass,
  );
}

class NoiseSettingsController extends Notifier<CallNoiseSettings> {
  @override
  CallNoiseSettings build() =>
      CallNoiseSettings.fromPrefs(ref.read(sharedPrefsProvider));
  void set(CallNoiseSettings v) {
    state = v;
    v.saveToPrefs(ref.read(sharedPrefsProvider));
  }
}

final callNoiseSettingsProvider =
    NotifierProvider<NoiseSettingsController, CallNoiseSettings>(
      NoiseSettingsController.new,
    );

/// How much data video calls use (Settings > Storage and data).
enum CallDataMode {
  /// Data saver on mobile data, best quality on Wi-Fi (the default).
  auto,

  /// Always the best quality (720p).
  high,

  /// Always low data: 360p at 15 frames a second, one stream.
  saver;

  String get label => switch (this) {
    CallDataMode.auto => 'Automatic',
    CallDataMode.high => 'Best quality',
    CallDataMode.saver => 'Data saver',
  };

  String get detail => switch (this) {
    CallDataMode.auto => 'Data saver on mobile data, best quality on Wi-Fi',
    CallDataMode.high => 'Sharpest picture · about 10–20 MB a minute',
    CallDataMode.saver => 'Lower picture quality · about 3–4 MB a minute',
  };
}

class CallDataModeController extends Notifier<CallDataMode> {
  static const _key = 'call_data_mode';

  @override
  CallDataMode build() {
    final v = ref.read(sharedPrefsProvider).getString(_key);
    return CallDataMode.values.where((m) => m.name == v).firstOrNull ??
        CallDataMode.auto;
  }

  void set(CallDataMode mode) {
    state = mode;
    ref.read(sharedPrefsProvider).setString(_key, mode.name);
  }

  /// Whether a call starting now should save data.
  Future<bool> saveDataNow() async {
    // "Use the least possible data" (Settings > Storage and data) always saves.
    if (DataSaver.instance.ultra) return true;
    switch (state) {
      case CallDataMode.high:
        return false;
      case CallDataMode.saver:
        return true;
      case CallDataMode.auto:
        try {
          final net = await Connectivity().checkConnectivity();
          // Wi-Fi or a cable: full quality. Mobile data (or unknown): save.
          return !(net.contains(ConnectivityResult.wifi) ||
              net.contains(ConnectivityResult.ethernet));
        } catch (_) {
          return false;
        }
    }
  }
}

final callDataModeProvider =
    NotifierProvider<CallDataModeController, CallDataMode>(
      CallDataModeController.new,
    );

/// LiveKit room options for a call: the defaults (720p, simulcast) or the
/// data saver (360p at 15 fps, ~350 kbps, a single stream, speech audio).
RoomOptions callRoomOptions({
  required bool saveData,
  bool lowAudio = false,
  CallNoiseSettings? noise,
}) => RoomOptions(
  adaptiveStream: true,
  dynacast: true,
  defaultAudioCaptureOptions: (noise ?? CallNoiseSettings.defaults).toCapture(),
  defaultCameraCaptureOptions: saveData
      ? const CameraCaptureOptions(
          params: VideoParametersPresets.h360_169,
          maxFrameRate: 15,
        )
      : const CameraCaptureOptions(),
  defaultVideoPublishOptions: saveData
      ? const VideoPublishOptions(
          videoEncoding: VideoEncoding(
            maxBitrate: 350 * 1000,
            maxFramerate: 15,
          ),
          // One layer only: simulcast uploads two or three copies.
          simulcast: false,
          degradationPreference: DegradationPreference.maintainFramerate,
        )
      : const VideoPublishOptions(),
  // lowAudio (the master switch): 16 kbps, still clear for speech.
  defaultAudioPublishOptions: lowAudio
      ? const AudioPublishOptions(
          encoding: AudioEncoding(maxBitrate: 16 * 1000),
        )
      : saveData
      ? const AudioPublishOptions(
          encoding: AudioEncoding(maxBitrate: 24 * 1000),
        )
      : const AudioPublishOptions(),
  // iOS: LiveKit publishes the screen track itself once the ReplayKit
  // broadcast starts, using these defaults. The BroadcastExtension
  // captures the whole device (other apps, home screen), not only ChitChat.
  defaultScreenShareCaptureOptions: const ScreenShareCaptureOptions(
    useiOSBroadcastExtension: true,
  ),
);
