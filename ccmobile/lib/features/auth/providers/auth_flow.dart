import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_repository.dart';

/// The OTP challenge between the phone screen and the code screen.
class PendingOtp extends Notifier<OtpChallenge?> {
  @override
  OtpChallenge? build() => null;
  void set(OtpChallenge? value) => state = value;
}

final pendingOtpProvider = NotifierProvider<PendingOtp, OtpChallenge?>(PendingOtp.new);

/// Whether this install has accepted the current terms (drives Welcome).
class TermsAccepted extends Notifier<bool> {
  TermsAccepted(this.initial);
  final bool initial;
  @override
  bool build() => initial;
  void accept() => state = true;
}
