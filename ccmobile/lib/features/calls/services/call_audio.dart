// LiveKit 2.15 marks its CallKit audio API experimental; it is the
// documented way to run under CallKit. Recheck when upgrading livekit_client.
// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../../core/platform/platform_info.dart';

/// iOS: incoming calls are answered through CallKit, and CallKit (not the
/// app) activates the audio session. If LiveKit starts its audio engine or
/// activates the session itself, iOS refuses it while the app is in the
/// background or locked, and the call connects with no sound.
///
/// So for a CallKit call LiveKit is told an external call system owns the
/// session ([AudioSessionManagementMode.externalCallSystem]) and its engine
/// stays gated off until CallKit reports the session active
/// (AppDelegate.swift CallAudioChannel, from provider(didActivate:)).
/// Outgoing calls do not use CallKit and keep LiveKit's normal handling.
/// Elsewhere (Android, web) everything here is a no-op.
class CallAudio {
  CallAudio._() {
    if (PlatformInfo.isIOS) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _onChanged(call.arguments == true);
      });
    }
  }
  static final instance = CallAudio._();

  static const _channel = MethodChannel('chitchat/call_audio');
  bool _callKitOwned = false;
  bool _active = false;

  Future<bool> _isActive() async {
    try {
      return await _channel.invokeMethod<bool>('isActive') ?? false;
    } catch (_) {
      return false;
    }
  }

  void _onChanged(bool active) {
    _active = active;
    if (_callKitOwned) unawaited(_applyEngine());
  }

  Future<void> _applyEngine() async {
    try {
      await AudioManager.instance.setEngineAvailability(
        _active ? AudioEngineAvailability.defaultAvailability : AudioEngineAvailability.none,
      );
    } catch (_) {
      // Microphone permission or session state; LiveKit reports it on publish.
    }
  }

  /// Before connecting the room for a call answered through CallKit.
  Future<void> beginCallKitCall() async {
    if (!PlatformInfo.isIOS) return;
    _callKitOwned = true;
    try {
      await AudioManager.instance.setAudioSessionManagementMode(AudioSessionManagementMode.externalCallSystem);
    } catch (_) {}
    // CallKit may already have activated the session (answered while the app
    // was closed, before Dart ran).
    _active = await _isActive();
    await _applyEngine();
  }

  /// Before an outgoing call, and after any call: LiveKit manages the session.
  Future<void> useAutomatic() async {
    if (!PlatformInfo.isIOS) return;
    final wasOwned = _callKitOwned;
    _callKitOwned = false;
    if (!wasOwned) return;
    try {
      await AudioManager.instance.setEngineAvailability(AudioEngineAvailability.defaultAvailability);
      await AudioManager.instance.setAudioSessionManagementMode(AudioSessionManagementMode.automatic);
    } catch (_) {}
  }
}
