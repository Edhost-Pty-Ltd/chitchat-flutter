import 'dart:ui' as ui;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../storage/local_prefs.dart';
import '../../core/platform/platform_info.dart';

/// What the backend stores about this device (users/{uid}/linkedDevices).
/// Same fields as the RN useLinkedDevices helpers.
class DeviceDescriptor {
  const DeviceDescriptor({
    required this.id,
    required this.name,
    required this.type,
    required this.os,
    required this.platform,
    required this.isPhysical,
  });

  /// Stable per install. Also the id of this device's push row
  /// (users/{uid}/devices/{id}), so removing a device stops its pushes.
  final String id;
  final String name;

  /// phone | tablet | desktop | web
  final String type;
  final String os;

  /// ios | android
  final String platform;

  /// False on simulators/emulators, where the face camera cannot run.
  final bool isPhysical;

  Map<String, dynamic> toRegisterJson() => {'deviceId': id, 'name': name, 'type': type, 'os': os, 'platform': platform};
}

const _deviceIdKey = 'device_id';

/// The install's device id (created on first use).
Future<String> stableDeviceId(SharedPreferences prefs) async {
  var id = prefs.getString(_deviceIdKey);
  if (id == null || id.isEmpty) {
    id = const Uuid().v4();
    await prefs.setString(_deviceIdKey, id);
  }
  return id;
}

Future<DeviceDescriptor> describeThisDevice(SharedPreferences prefs) async {
  final id = await stableDeviceId(prefs);
  final info = DeviceInfoPlugin();
  if (PlatformInfo.isWeb) {
    // "Chrome on macOS" in the phone's Linked devices list.
    String browser = 'Browser';
    String os = '';
    try {
      final w = await info.webBrowserInfo;
      browser = switch (w.browserName) {
        BrowserName.chrome => 'Chrome',
        BrowserName.edge => 'Edge',
        BrowserName.firefox => 'Firefox',
        BrowserName.safari => 'Safari',
        BrowserName.opera => 'Opera',
        BrowserName.samsungInternet => 'Samsung Internet',
        _ => 'Browser',
      };
      os = w.platform ?? '';
    } catch (_) {}
    final osName = switch (os.toLowerCase()) {
      final o when o.startsWith('mac') => 'macOS',
      final o when o.startsWith('win') => 'Windows',
      final o when o.contains('linux') => 'Linux',
      final o when o.contains('iphone') || o.contains('ipad') => 'iOS',
      _ => os,
    };
    return DeviceDescriptor(
      id: id,
      name: osName.isEmpty ? '$browser (web)' : '$browser on $osName',
      type: 'web',
      os: osName.isEmpty ? 'Web' : 'Web · $osName',
      platform: 'web',
      isPhysical: true,
    );
  }
  // Desktop apps are companions like the browser (platform 'web' on the
  // server: they take on the app of the phone that links them).
  if (PlatformInfo.isDesktop) {
    var name = '';
    var osName = 'Desktop';
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.macOS:
          final m = await info.macOsInfo;
          name = m.computerName;
          osName = 'macOS ${m.majorVersion}.${m.minorVersion} · ${m.model}';
        case TargetPlatform.windows:
          final w = await info.windowsInfo;
          name = w.computerName;
          osName = w.productName;
        case TargetPlatform.linux:
          final l = await info.linuxInfo;
          name = l.prettyName;
          osName = l.prettyName;
        default:
          break;
      }
    } catch (_) {
      // Device details are cosmetic; link with the generic name.
    }
    final label = switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.windows => 'Windows PC',
      _ => 'Linux PC',
    };
    return DeviceDescriptor(
      id: id,
      name: name.isNotEmpty ? name : 'ChitChat for $label',
      type: 'desktop',
      os: osName,
      platform: 'web',
      isPhysical: true,
    );
  }
  if (PlatformInfo.isIOS) {
    final i = await info.iosInfo;
    final isPad = i.model.toLowerCase().contains('ipad');
    return DeviceDescriptor(
      id: id,
      name: i.name.isNotEmpty ? i.name : (isPad ? 'iPad' : 'iPhone'),
      type: isPad ? 'tablet' : 'phone',
      os: '${i.systemName} ${i.systemVersion} · ${i.utsname.machine}',
      platform: 'ios',
      isPhysical: i.isPhysicalDevice,
    );
  }
  final a = await info.androidInfo;
  final isPc = a.systemFeatures.contains('android.hardware.type.pc');
  final model = '${a.manufacturer} ${a.model}'.trim();
  return DeviceDescriptor(
    id: id,
    name: model.isNotEmpty ? model : 'Android Phone (API ${a.version.sdkInt})',
    type: isPc ? 'desktop' : (_isTabletScreen() ? 'tablet' : 'phone'),
    os: 'Android ${a.version.release} · ${a.model}',
    platform: 'android',
    isPhysical: a.isPhysicalDevice,
  );
}

/// Android has no tablet flag; a shortest side of 600 dp is the usual test.
bool _isTabletScreen() {
  final views = ui.PlatformDispatcher.instance.views;
  if (views.isEmpty) return false;
  final v = views.first;
  final size = v.physicalSize / v.devicePixelRatio;
  return size.shortestSide >= 600;
}

final thisDeviceProvider = FutureProvider<DeviceDescriptor>((ref) => describeThisDevice(ref.watch(sharedPrefsProvider)));
