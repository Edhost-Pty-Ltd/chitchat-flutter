/// Payment configuration
/// 
/// Copy this file to `payment_config.dart` and add your actual keys.
/// Never commit `payment_config.dart` to version control!
library;

class PaymentConfig {
  // Stripe Configuration
  static const String stripePublishableKey = 'pk_test_YOUR_PUBLISHABLE_KEY_HERE';
  static const String stripeBackendUrl = 'https://your-backend-api.com/payments';
  
  // Payment Gateway Mode
  static const bool useMockGateway = true; // Set to false in production
  
  // Currency
  static const String defaultCurrency = 'USD';
  
  // Payment Methods
  static const bool enableApplePay = false; // Enable after SDK integration
  static const bool enableGooglePay = false; // Enable after SDK integration
  static const bool enableEFT = false; // Enable when ready
}

/// Create a `payment_config.dart` file with your actual configuration:
/// 
/// ```dart
/// class PaymentConfig {
///   static const String stripePublishableKey = 'pk_test_51ABC...';
///   static const String stripeBackendUrl = 'https://api.yourapp.com/payments';
///   static const bool useMockGateway = false;
///   static const String defaultCurrency = 'USD';
///   static const bool enableApplePay = true;
///   static const bool enableGooglePay = true;
///   static const bool enableEFT = false;
/// }
/// ```
/// 
/// Then add to .gitignore:
/// ```
/// lib/features/business/config/payment_config.dart
/// ```
