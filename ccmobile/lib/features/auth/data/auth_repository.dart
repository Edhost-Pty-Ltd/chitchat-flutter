import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/utils/formatters.dart';

class OtpChallenge {
  const OtpChallenge({
    required this.id,
    required this.phone,
    required this.sentAt,
    required this.resendAfter,
  });
  final String id;
  final String phone;
  final DateTime sentAt;
  final Duration resendAfter;
}

/// The code was right but this account asks for its two-step PIN too.
class PinRequired implements Exception {
  const PinRequired(this.ticket, this.phone);
  final String ticket;
  final String phone;
}

/// Phone sign-in through our own OTP functions + Firebase custom tokens.
class AuthRepository {
  AuthRepository(this._auth, this._api, this._media, this._prefs, this._brand);
  final FirebaseAuth _auth;
  final FunctionsApi _api;
  final MediaService _media;
  final LocalPrefs _prefs;
  final BrandConfig _brand;

  Future<OtpChallenge> requestOtp(String e164) async {
    final r = await _api.requestOtp(e164, app: _brand.appKey);
    return OtpChallenge(
      id: r.challengeId,
      phone: r.phone,
      sentAt: DateTime.now(),
      resendAfter: Duration(seconds: r.resendAfterSeconds),
    );
  }

  /// Switch to a different app variant without OTP — only works when the user
  /// is already signed in on the same phone number in the other app.
  /// Returns true when the account has a profile; false means it's new.
  Future<bool> switchApp() async {
    final current = _auth.currentUser;
    if (current == null) throw const AppException('You are not signed in.');
    final r = await _api.switchApp(_brand.appKey);
    final phone = r.phone.isNotEmpty ? r.phone : (current.phoneNumber ?? '');
    await _signInWithToken(r.customToken, phone);
    return r.hasProfile;
  }

  /// Verifies the code and signs in. Returns whether the account already has a profile.
  /// Throws [PinRequired] when the account has two-step verification on: the
  /// caller asks for the PIN and finishes with [completePinSignIn].
  Future<bool> verifyOtp(OtpChallenge challenge, String code) async {
    final r = await _api.verifyOtp(challenge.id, code);
    final phone = r.phone.isNotEmpty ? r.phone : challenge.phone;
    final ticket = r.pinTicket;
    if (ticket != null) throw PinRequired(ticket, phone);
    await _signInWithToken(r.customToken!, phone);
    return r.hasProfile;
  }

  /// Second step of a sign-in on a new phone: the PIN trades the ticket for the token.
  Future<void> completePinSignIn(PinRequired pending, String pin) async {
    final r = await _api.verifyTwoStepPin(pending.ticket, pin);
    await _signInWithToken(
      r.customToken,
      r.phone.isNotEmpty ? r.phone : pending.phone,
    );
  }

  Future<void> _signInWithToken(String customToken, String phone) async {
    // A number can only be active in one app at a time. If this phone
    // previously signed into the other app with the same number, sign out
    // first so the new session cleanly takes over (like WhatsApp Business /
    // WhatsApp: they share one phone number, one session at a time).
    final prevApp = _prefs.lastAppForNumber(phone);
    if (prevApp != null && prevApp != _brand.appKey) {
      // Sign out the existing session before signing into the new one.
      try {
        await _auth.signOut();
      } catch (_) {}
    }
    try {
      await _auth.signInWithCustomToken(customToken);
    } on FirebaseAuthException catch (e) {
      throw AppException(
        e.message ?? 'Sign-in failed. Please try again.',
        code: e.code,
        cause: e,
      );
    }
    await _prefs.rememberNumber(phone);
    await _prefs.setLastAppForNumber(phone, _brand.appKey);
  }

  Future<void> completeRegistration({
    required String displayName,
    String? firstName,
    String? lastName,
    String? about,
    File? photo,
    String? email,
    String? website,
    String? industry,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      throw const AppException(
        'Your session expired. Verify your number again.',
        code: 'unauthenticated',
      );
    }
    String? photoPath;
    if (photo != null) {
      final compressed = await _media.compressImage(photo, maxEdge: 800);
      photoPath = (await _media.upload(
        compressed,
        folder: 'avatars/$uid',
        maxBytes: MediaLimits.avatarBytes,
      )).path;
    }
    await _api.completeRegistration({
      'app': _brand.appKey,
      'displayName': displayName.trim(),
      'firstName': ?firstName?.trim(),
      'lastName': ?lastName?.trim(),
      'about': ?about,
      'photoPath': ?photoPath,
      'acceptedTermsVersion': BrandConfig.termsVersion,
      if (_brand.isBusiness)
        'business': {
          'email': email?.trim() ?? '',
          'website': ?website?.trim(),
          'industry': ?industry?.trim(),
          // The user can change this in Business profile > Working hours.
          'timezone': 'Africa/Johannesburg',
        },
    });
  }

  Future<OtpChallenge> requestNumberChange(String newE164) async {
    final r = await _api.requestOtp(
      newE164,
      app: _brand.appKey,
      purpose: 'changeNumber',
    );
    return OtpChallenge(
      id: r.challengeId,
      phone: r.phone,
      sentAt: DateTime.now(),
      resendAfter: Duration(seconds: r.resendAfterSeconds),
    );
  }

  Future<String> confirmNumberChange(
    OtpChallenge challenge,
    String code,
  ) async {
    final oldPhone = _auth.currentUser?.phoneNumber ?? '';
    final r = await _api.confirmNumberChange(challenge.id, code);
    if (r.customToken != null) {
      try {
        await _auth.signInWithCustomToken(r.customToken!);
      } on FirebaseAuthException catch (e) {
        throw AppException(
          e.message ?? 'Your number changed. Please sign in again.',
          code: e.code,
          cause: e,
        );
      }
    }
    await _prefs.forgetNumber(oldPhone);
    await _prefs.rememberNumber(r.phone);
    return r.phone;
  }

  Future<void> signOut() => _auth.signOut();

  String prettyKnown(String e164) => prettyPhone(e164);
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(firebaseAuthProvider),
    ref.watch(functionsApiProvider),
    ref.watch(mediaServiceProvider),
    ref.watch(localPrefsProvider),
    ref.watch(brandProvider),
  ),
);
