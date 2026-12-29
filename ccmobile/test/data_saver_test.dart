import 'package:chitchat/core/data_saver/data_saver.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('auto-download decision', () {
    const defaults = DataSaverSettings();

    test('defaults keep today\'s behaviour: photos and audio on any network, videos and documents on tap', () {
      expect(defaults.shouldAutoDownload(MediaKind.photo, NetworkKind.mobile), isTrue);
      expect(defaults.shouldAutoDownload(MediaKind.audio, NetworkKind.wifi), isTrue);
      expect(defaults.shouldAutoDownload(MediaKind.video, NetworkKind.wifi), isFalse);
      expect(defaults.shouldAutoDownload(MediaKind.document, NetworkKind.wifi), isFalse);
    });

    test('Wi-Fi choice downloads on Wi-Fi only', () {
      final s = defaults.copyWith(video: AutoDownload.wifi);
      expect(s.shouldAutoDownload(MediaKind.video, NetworkKind.wifi), isTrue);
      expect(s.shouldAutoDownload(MediaKind.video, NetworkKind.mobile), isFalse);
      expect(s.shouldAutoDownload(MediaKind.video, NetworkKind.offline), isFalse);
    });

    test('nothing downloads while offline, even with Wi-Fi and mobile data', () {
      expect(defaults.shouldAutoDownload(MediaKind.photo, NetworkKind.offline), isFalse);
    });

    test('the master switch caps every kind at Wi-Fi', () {
      final s = defaults.copyWith(ultra: true, video: AutoDownload.wifiAndMobile, documents: AutoDownload.wifi);
      for (final k in MediaKind.values) {
        expect(s.shouldAutoDownload(k, NetworkKind.mobile), isFalse, reason: '$k on mobile data');
      }
      expect(s.shouldAutoDownload(MediaKind.photo, NetworkKind.wifi), isTrue);
      expect(s.shouldAutoDownload(MediaKind.video, NetworkKind.wifi), isTrue);
      expect(s.effectivePolicy(MediaKind.video), AutoDownload.wifi);
    });

    test('the master switch never turns a Never into a download', () {
      final s = defaults.copyWith(ultra: true, photos: AutoDownload.never);
      expect(s.shouldAutoDownload(MediaKind.photo, NetworkKind.wifi), isFalse);
    });

    test('background sync waits for Wi-Fi with the master switch on', () {
      expect(defaults.allowsBackgroundSync(NetworkKind.mobile), isTrue);
      final s = defaults.copyWith(ultra: true);
      expect(s.allowsBackgroundSync(NetworkKind.mobile), isFalse);
      expect(s.allowsBackgroundSync(NetworkKind.offline), isFalse);
      expect(s.allowsBackgroundSync(NetworkKind.wifi), isTrue);
    });
  });

  group('network kind', () {
    test('Wi-Fi and cable are Wi-Fi, even next to mobile', () {
      expect(networkKindOf([ConnectivityResult.wifi, ConnectivityResult.mobile]), NetworkKind.wifi);
      expect(networkKindOf([ConnectivityResult.ethernet]), NetworkKind.wifi);
    });
    test('mobile, VPN and others count as mobile data', () {
      expect(networkKindOf([ConnectivityResult.mobile]), NetworkKind.mobile);
      expect(networkKindOf([ConnectivityResult.vpn]), NetworkKind.mobile);
    });
    test('none and empty are offline', () {
      expect(networkKindOf([ConnectivityResult.none]), NetworkKind.offline);
      expect(networkKindOf(const []), NetworkKind.offline);
    });
  });

  group('upload presets', () {
    test('Standard is the long-standing 1600 px / 80', () {
      expect(imagePresetFor(quality: UploadQuality.standard, ultra: false), const ImagePreset(1600, 80));
    });
    test('HD is 4096 px / 92', () {
      expect(imagePresetFor(quality: UploadQuality.hd, ultra: false), const ImagePreset(4096, 92));
    });
    test('the master switch is 1280 px / 70, also over an HD setting', () {
      expect(imagePresetFor(quality: UploadQuality.standard, ultra: true), const ImagePreset(1280, 70));
      expect(imagePresetFor(quality: UploadQuality.hd, ultra: true), const ImagePreset(1280, 70));
    });
    test('the HD tap on one send wins over the switch; an explicit no beats an HD setting', () {
      expect(imagePresetFor(quality: UploadQuality.standard, ultra: true, hdForThisSend: true), const ImagePreset(4096, 92));
      expect(imagePresetFor(quality: UploadQuality.hd, ultra: false, hdForThisSend: false), const ImagePreset(1600, 80));
    });
    test('videos: 720p, 480p with the switch, as recorded for HD', () {
      expect(videoPresetFor(ultra: false), VideoPreset.p720);
      expect(videoPresetFor(ultra: true), VideoPreset.p480);
      expect(videoPresetFor(ultra: true, hdForThisSend: true), isNull);
    });
    test('small videos are not re-encoded', () {
      expect(videoCompressionFloorBytes(ultra: false), greaterThan(videoCompressionFloorBytes(ultra: true)));
    });
  });

  group('savings math', () {
    test('saved is the difference, never negative', () {
      expect(bytesSaved(5000000, 1200000), 3800000);
      expect(bytesSaved(1000, 1000), 0);
      expect(bytesSaved(1000, 4000), 0);
      expect(bytesSaved(1000, 0), 0);
    });
    test('a compressed copy is kept only when it is at least 5% smaller', () {
      expect(compressionWorthKeeping(1000000, 940000), isTrue);
      expect(compressionWorthKeeping(1000000, 960000), isFalse);
      expect(compressionWorthKeeping(1000000, 0), isFalse);
    });
    test('a data-saver video call saves the difference between best and saver rates', () {
      final saved = callBytesSaved(duration: const Duration(minutes: 2), video: true, saverVideo: true, lowAudio: false);
      expect(saved, ((videoCallBestBytesPerMinute - videoCallSaverBytesPerMinute) * 2).round());
    });
    test('a voice call saves only with low audio, and little', () {
      expect(callBytesSaved(duration: const Duration(minutes: 10), video: false, saverVideo: true, lowAudio: false), 0);
      final low = callBytesSaved(duration: const Duration(minutes: 10), video: false, saverVideo: false, lowAudio: true);
      expect(low, ((voiceCallBestBytesPerMinute - voiceCallLowBytesPerMinute) * 10).round());
      expect(low, lessThan(2 * 1024 * 1024));
    });
    test('no time, no savings', () {
      expect(callBytesSaved(duration: Duration.zero, video: true, saverVideo: true, lowAudio: true), 0);
      expect(callBytesUsed(duration: Duration.zero, video: true, saverVideo: true, lowAudio: true), 0);
    });
    test('used data is higher at best quality than in the saver', () {
      const d = Duration(minutes: 3);
      expect(
        callBytesUsed(duration: d, video: true, saverVideo: false, lowAudio: false),
        greaterThan(callBytesUsed(duration: d, video: true, saverVideo: true, lowAudio: true)),
      );
    });
  });

  group('settings', () {
    test('round-trip through JSON', () {
      const s = DataSaverSettings(
        ultra: true,
        photos: AutoDownload.wifi,
        audio: AutoDownload.never,
        video: AutoDownload.wifiAndMobile,
        documents: AutoDownload.wifi,
        photoQuality: UploadQuality.hd,
      );
      final back = DataSaverSettings.fromJson(s.toJson());
      expect(back.toJson(), s.toJson());
    });
    test('unknown or missing values fall back to the defaults', () {
      final s = DataSaverSettings.fromJson({'photos': 'bogus', 'ultra': 'yes'});
      expect(s.photos, AutoDownload.wifiAndMobile);
      expect(s.ultra, isFalse);
      expect(s.video, AutoDownload.never);
    });
  });
}
