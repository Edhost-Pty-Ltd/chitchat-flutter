/// Test phone numbers that bypass facial recognition verification.
/// 
/// These accounts are automatically marked as "verified" without requiring
/// face capture. Used for internal testing and QA on TestFlight/Play Console.
/// 
/// **IMPORTANT:** This list is compiled into the app. Do not add real user
/// phone numbers here. Only use test numbers configured in Firebase Console
/// (Authentication → Phone → Phone numbers for testing).
class TestAccounts {
  static const _testPhoneNumbers = {
    '+27841234567',  // Test account 1
    '+27641234567',  // Test account 2
    // Add more test numbers here as needed
  };

  /// Check if a phone number is a test account that should skip verification.
  static bool isTestAccount(String phoneNumber) {
    // Normalize: remove spaces, dashes, parentheses
    final normalized = phoneNumber.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    return _testPhoneNumbers.contains(normalized);
  }

  /// Mark a user as verified without face capture (test accounts only).
  static bool shouldSkipFaceVerification(String phoneNumber) {
    return isTestAccount(phoneNumber);
  }
}
