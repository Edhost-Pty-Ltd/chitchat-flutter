import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/local_prefs.dart';

/// Data saver: the settings under Settings > Storage and data, and the pure
/// rules that turn them into decisions (what to download on this network,
/// how hard to compress an upload, how much data a choice saved).
///
/// The rules are plain functions so they are easy to test. [DataSaver.instance]
/// holds the current settings and network for code that has no `ref`
/// (repositories, caches, native-facing helpers).

/// What kind of media is being fetched.
enum MediaKind { photo, audio, video, document }

/// Which networks may download a kind of media without a tap.
enum AutoDownload {
  never('Never'),
  wifi('Wi-Fi'),
  wifiAndMobile('Wi-Fi and mobile data');

  const AutoDownload(this.label);
  final String label;
}

enum NetworkKind { wifi, mobile, offline }

/// Quality of photos I send.
enum UploadQuality {
  standard('Standard', 'Smaller files, sends faster and uses less data'),
  hd('HD', 'Sharper photos, up to 4096 px. Uses more data');

  const UploadQuality(this.label, this.detail);
  final String label;
  final String detail;
}

/// How a photo is resized before it is uploaded.
class ImagePreset {
  const ImagePreset(this.maxEdge, this.quality);
  final int maxEdge;
  final int quality;

  @override
  bool operator ==(Object other) =>
      other is ImagePreset &&
      other.maxEdge == maxEdge &&
      other.quality == quality;
  @override
  int get hashCode => Object.hash(maxEdge, quality);
  @override
  String toString() => 'ImagePreset($maxEdge px, q$quality)';
}

/// How a video is re-encoded before it is uploaded.
class VideoPreset {
  const VideoPreset(this.height, this.bitrate);

  /// Short edge target in pixels (480 or 720).
  final int height;
  final int bitrate;

  static const p720 = VideoPreset(720, 2500000);
  static const p480 = VideoPreset(480, 900000);

  @override
  bool operator ==(Object other) =>
      other is VideoPreset &&
      other.height == height &&
      other.bitrate == bitrate;
  @override
  int get hashCode => Object.hash(height, bitrate);
}

/// Photos: Standard 1600 px / 80 (the long-standing default), HD 4096 px / 92,
/// the master switch 1280 px / 70. An HD tap on one send beats the switch.
ImagePreset imagePresetFor({
  required UploadQuality quality,
  required bool ultra,
  bool? hdForThisSend,
}) {
  if (hdForThisSend == true) return const ImagePreset(4096, 92);
  if (ultra) return const ImagePreset(1280, 70);
  if (hdForThisSend == null && quality == UploadQuality.hd) {
    return const ImagePreset(4096, 92);
  }
  return const ImagePreset(1600, 80);
}

/// Videos: null (send as recorded) for an HD send, 480p with the master
/// switch, 720p otherwise.
VideoPreset? videoPresetFor({required bool ultra, bool? hdForThisSend}) {
  if (hdForThisSend == true) return null;
  return ultra ? VideoPreset.p480 : VideoPreset.p720;
}

/// A video smaller than this is sent as it is: re-encoding rarely helps.
int videoCompressionFloorBytes({required bool ultra}) =>
    ultra ? 2 * 1024 * 1024 : 8 * 1024 * 1024;

/// Whether the saved copy is worth keeping: only if it is at least 5% smaller.
bool compressionWorthKeeping(int original, int compressed) =>
    compressed > 0 && compressed < original * 0.95;

/// Bytes saved by sending [sent] instead of [original] (never negative).
int bytesSaved(int original, int sent) =>
    original > sent && sent > 0 ? original - sent : 0;

// ── Call savings (estimates, shown as "about") ──
const _mb = 1024 * 1024;

/// What a minute of video call costs at best quality and in the data saver
/// (matches the text under Settings > Storage and data > Video calls).
const videoCallBestBytesPerMinute = 15 * _mb;
const videoCallSaverBytesPerMinute = 3.5 * _mb;

/// A voice call at the default and the lowest audio bitrate (32 and 16 kbps).
const voiceCallBestBytesPerMinute = 32000 / 8 * 60;
const voiceCallLowBytesPerMinute = 16000 / 8 * 60;

/// Estimated data a call did not use. [saverVideo]: a video call ran in the
/// data saver. [lowAudio]: the master switch kept the audio bitrate low.
int callBytesSaved({
  required Duration duration,
  required bool video,
  required bool saverVideo,
  required bool lowAudio,
}) {
  final minutes = duration.inMilliseconds / 60000;
  if (minutes <= 0) return 0;
  var saved = 0.0;
  if (video && saverVideo) {
    saved +=
        (videoCallBestBytesPerMinute - videoCallSaverBytesPerMinute) * minutes;
  }
  if (lowAudio) {
    saved +=
        (voiceCallBestBytesPerMinute - voiceCallLowBytesPerMinute) * minutes;
  }
  return saved.round();
}

/// Estimated data a call used, for the usage screen.
int callBytesUsed({
  required Duration duration,
  required bool video,
  required bool saverVideo,
  required bool lowAudio,
}) {
  final minutes = duration.inMilliseconds / 60000;
  if (minutes <= 0) return 0;
  final audio =
      (lowAudio ? voiceCallLowBytesPerMinute : voiceCallBestBytesPerMinute) *
      minutes;
  if (!video) return audio.round();
  final v =
      (saverVideo
          ? videoCallSaverBytesPerMinute
          : videoCallBestBytesPerMinute) *
      minutes;
  return (v + audio).round();
}

class DataSaverSettings {
  const DataSaverSettings({
    this.ultra = false,
    this.photos = AutoDownload.wifiAndMobile,
    this.audio = AutoDownload.wifiAndMobile,
    this.video = AutoDownload.never,
    this.documents = AutoDownload.never,
    this.photoQuality = UploadQuality.standard,
  });

  /// "Use the least possible data".
  final bool ultra;
  final AutoDownload photos;
  final AutoDownload audio;
  final AutoDownload video;
  final AutoDownload documents;
  final UploadQuality photoQuality;

  AutoDownload policyFor(MediaKind kind) => switch (kind) {
    MediaKind.photo => photos,
    MediaKind.audio => audio,
    MediaKind.video => video,
    MediaKind.document => documents,
  };

  /// The choice that applies: the master switch caps every kind at Wi-Fi.
  AutoDownload effectivePolicy(MediaKind kind) {
    final p = policyFor(kind);
    if (ultra && p == AutoDownload.wifiAndMobile) return AutoDownload.wifi;
    return p;
  }

  /// May [kind] download without a tap on [network]?
  bool shouldAutoDownload(MediaKind kind, NetworkKind network) {
    switch (effectivePolicy(kind)) {
      case AutoDownload.never:
        return false;
      case AutoDownload.wifi:
        return network == NetworkKind.wifi;
      case AutoDownload.wifiAndMobile:
        return network != NetworkKind.offline;
    }
  }

  /// Background work (chat history sync, contacts) waits for Wi-Fi with the switch on.
  bool allowsBackgroundSync(NetworkKind network) =>
      !ultra || network == NetworkKind.wifi;

  DataSaverSettings copyWith({
    bool? ultra,
    AutoDownload? photos,
    AutoDownload? audio,
    AutoDownload? video,
    AutoDownload? documents,
    UploadQuality? photoQuality,
  }) => DataSaverSettings(
    ultra: ultra ?? this.ultra,
    photos: photos ?? this.photos,
    audio: audio ?? this.audio,
    video: video ?? this.video,
    documents: documents ?? this.documents,
    photoQuality: photoQuality ?? this.photoQuality,
  );

  Map<String, dynamic> toJson() => {
    'ultra': ultra,
    'photos': photos.name,
    'audio': audio.name,
    'video': video.name,
    'documents': documents.name,
    'photoQuality': photoQuality.name,
  };

  factory DataSaverSettings.fromJson(Map<String, dynamic> j) {
    T pick<T extends Enum>(List<T> values, Object? v, T fallback) =>
        values.where((e) => e.name == v).firstOrNull ?? fallback;
    const d = DataSaverSettings();
    return DataSaverSettings(
      ultra: j['ultra'] == true,
      photos: pick(AutoDownload.values, j['photos'], d.photos),
      audio: pick(AutoDownload.values, j['audio'], d.audio),
      video: pick(AutoDownload.values, j['video'], d.video),
      documents: pick(AutoDownload.values, j['documents'], d.documents),
      photoQuality: pick(
        UploadQuality.values,
        j['photoQuality'],
        d.photoQuality,
      ),
    );
  }
}

NetworkKind networkKindOf(List<ConnectivityResult> results) {
  if (results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet)) {
    return NetworkKind.wifi;
  }
  if (results.isEmpty || results.every((r) => r == ConnectivityResult.none)) {
    return NetworkKind.offline;
  }
  // Mobile, VPN, Bluetooth, other: counted as mobile data, the safe side.
  return NetworkKind.mobile;
}

/// Current settings and network, readable without a `ref`.
class DataSaver {
  DataSaver._();
  static final instance = DataSaver._();
  static const _key = 'data_saver_v1';

  DataSaverSettings settings = const DataSaverSettings();

  /// Until the first reading, assume mobile data (never spend data by mistake).
  NetworkKind network = NetworkKind.mobile;
  SharedPreferences? _prefs;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  /// Loads the saved settings and starts following the network.
  void init(SharedPreferences prefs) {
    _prefs = prefs;
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        settings = DataSaverSettings.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      } catch (_) {}
    }
    if (_sub != null) return;
    try {
      Connectivity()
          .checkConnectivity()
          .then((r) => network = networkKindOf(r))
          .catchError((_) => NetworkKind.mobile);
      _sub = Connectivity().onConnectivityChanged.listen(
        (r) => network = networkKindOf(r),
        onError: (_) {},
      );
    } catch (e) {
      debugPrint('[dataSaver] connectivity unavailable: $e');
    }
  }

  void update(DataSaverSettings next) {
    settings = next;
    _prefs?.setString(_key, jsonEncode(next.toJson()));
  }

  bool get ultra => settings.ultra;
  bool autoDownload(MediaKind kind) =>
      settings.shouldAutoDownload(kind, network);
  bool get backgroundSyncAllowed => settings.allowsBackgroundSync(network);

  /// Network right now (fresh reading, for the moment a decision matters).
  Future<NetworkKind> refreshNetwork() async {
    try {
      network = networkKindOf(await Connectivity().checkConnectivity());
    } catch (_) {}
    return network;
  }
}

class DataSaverController extends Notifier<DataSaverSettings> {
  @override
  DataSaverSettings build() {
    // Normally loaded at start-up (bootstrap); this covers tests and hot restarts.
    if (DataSaver.instance._prefs == null) {
      try {
        DataSaver.instance.init(ref.read(sharedPrefsProvider));
      } catch (_) {}
    }
    return DataSaver.instance.settings;
  }

  void _set(DataSaverSettings s) {
    state = s;
    DataSaver.instance.update(s);
  }

  void setUltra(bool on) => _set(state.copyWith(ultra: on));
  void setAuto(MediaKind kind, AutoDownload v) => _set(switch (kind) {
    MediaKind.photo => state.copyWith(photos: v),
    MediaKind.audio => state.copyWith(audio: v),
    MediaKind.video => state.copyWith(video: v),
    MediaKind.document => state.copyWith(documents: v),
  });
  void setPhotoQuality(UploadQuality q) =>
      _set(state.copyWith(photoQuality: q));
}

final dataSaverProvider =
    NotifierProvider<DataSaverController, DataSaverSettings>(
      DataSaverController.new,
    );
