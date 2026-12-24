import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Security settings model — plain immutable value object (no codegen needed)
class SecuritySettings {
  const SecuritySettings({
    required this.pinEnabled,
    required this.biometricsEnabled,
    required this.pinLength,
  });

  final bool pinEnabled;
  final bool biometricsEnabled;
  final int pinLength;

  SecuritySettings copyWith({
    bool? pinEnabled,
    bool? biometricsEnabled,
    int? pinLength,
  }) => SecuritySettings(
    pinEnabled: pinEnabled ?? this.pinEnabled,
    biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
    pinLength: pinLength ?? this.pinLength,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SecuritySettings &&
          other.pinEnabled == pinEnabled &&
          other.biometricsEnabled == biometricsEnabled &&
          other.pinLength == pinLength;

  @override
  int get hashCode => Object.hash(pinEnabled, biometricsEnabled, pinLength);
}

/// Security repository for PIN and biometric authentication
class SecurityRepository {
  SecurityRepository({
    required FlutterSecureStorage secureStorage,
    required SharedPreferences prefs,
  }) : _secureStorage = secureStorage,
       _prefs = prefs;

  final FlutterSecureStorage _secureStorage;
  final SharedPreferences _prefs;

  static const _pinKey = 'app_pin';
  static const _biometricsKey = 'biometrics_enabled';
  static const _pinLengthKey = 'pin_length';

  /// Setup PIN for the first time
  Future<void> setupPin({
    required String pin,
    required bool enableBiometrics,
  }) async {
    await _secureStorage.write(key: _pinKey, value: pin);
    await _prefs.setBool(_biometricsKey, enableBiometrics);
    await _prefs.setInt(_pinLengthKey, pin.length);
  }

  /// Verify entered PIN
  Future<bool> verifyPin(String pin) async {
    final storedPin = await _secureStorage.read(key: _pinKey);
    return storedPin == pin;
  }

  /// Check if PIN is enabled
  Future<bool> isPinEnabled() async {
    final pin = await _secureStorage.read(key: _pinKey);
    return pin != null && pin.isNotEmpty;
  }

  /// Check if biometrics is enabled
  Future<bool> isBiometricsEnabled() async {
    return _prefs.getBool(_biometricsKey) ?? false;
  }

  /// Get current security settings
  Future<SecuritySettings> getSettings() async {
    final pinEnabled = await isPinEnabled();
    final biometricsEnabled = await isBiometricsEnabled();
    final pinLength = _prefs.getInt(_pinLengthKey) ?? 4;

    return SecuritySettings(
      pinEnabled: pinEnabled,
      biometricsEnabled: biometricsEnabled,
      pinLength: pinLength,
    );
  }

  /// Update biometrics setting
  Future<void> setBiometricsEnabled(bool enabled) async {
    await _prefs.setBool(_biometricsKey, enabled);
  }

  /// Change PIN
  Future<bool> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    final isValid = await verifyPin(oldPin);
    if (!isValid) return false;

    await _secureStorage.write(key: _pinKey, value: newPin);
    await _prefs.setInt(_pinLengthKey, newPin.length);
    return true;
  }

  /// Remove PIN (disable PIN lock)
  Future<bool> removePin(String pin) async {
    final isValid = await verifyPin(pin);
    if (!isValid) return false;

    await _secureStorage.delete(key: _pinKey);
    await _prefs.remove(_biometricsKey);
    await _prefs.remove(_pinLengthKey);
    return true;
  }

  /// Stream of security settings changes
  Stream<SecuritySettings> watchSettings() async* {
    while (true) {
      yield await getSettings();
      await Future.delayed(const Duration(seconds: 1));
    }
  }
}

/// Provider for security repository
final securityRepositoryProvider = Provider<SecurityRepository>((ref) {
  throw UnimplementedError('securityRepositoryProvider must be overridden');
});

/// Provider for security settings
final securitySettingsProvider = FutureProvider<SecuritySettings>((ref) async {
  return ref.watch(securityRepositoryProvider).getSettings();
});

/// Provider for PIN enabled status
final pinEnabledProvider = FutureProvider<bool>((ref) async {
  return ref.watch(securityRepositoryProvider).isPinEnabled();
});
