/// Abstract payment gateway interface
/// Implement this for different payment providers (Stripe, PayPal, etc.)
abstract class PaymentGateway {
  /// Initialize the payment gateway
  Future<void> initialize(String apiKey);

  /// Create a payment intent
  Future<PaymentIntent> createPaymentIntent({
    required double amount,
    required String currency,
    required String customerId,
    Map<String, dynamic>? metadata,
  });

  /// Confirm a payment
  Future<PaymentResult> confirmPayment({
    required String paymentIntentId,
    required PaymentMethodData paymentMethod,
  });

  /// Process Apple Pay payment
  Future<PaymentResult> processApplePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  });

  /// Process Google Pay payment
  Future<PaymentResult> processGooglePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  });

  /// Refund a payment
  Future<RefundResult> refundPayment({
    required String paymentIntentId,
    double? amount, // null = full refund
    String? reason,
  });

  /// Get payment status
  Future<PaymentStatus> getPaymentStatus(String paymentIntentId);
}

// ─────────────────────────────────────────────────────────────────────────────
// Models
// ─────────────────────────────────────────────────────────────────────────────

class PaymentIntent {
  const PaymentIntent({
    required this.id,
    required this.clientSecret,
    required this.amount,
    required this.currency,
    required this.status,
  });

  final String id;
  final String clientSecret;
  final double amount;
  final String currency;
  final PaymentStatus status;
}

class PaymentMethodData {
  const PaymentMethodData({
    required this.type,
    this.cardNumber,
    this.expiryMonth,
    this.expiryYear,
    this.cvv,
    this.cardholderName,
    this.token,
  });

  final PaymentMethodType type;
  final String? cardNumber;
  final String? expiryMonth;
  final String? expiryYear;
  final String? cvv;
  final String? cardholderName;
  final Map<String, dynamic>? token; // For Apple Pay / Google Pay

  factory PaymentMethodData.card({
    required String cardNumber,
    required String expiryMonth,
    required String expiryYear,
    required String cvv,
    required String cardholderName,
  }) {
    return PaymentMethodData(
      type: PaymentMethodType.card,
      cardNumber: cardNumber,
      expiryMonth: expiryMonth,
      expiryYear: expiryYear,
      cvv: cvv,
      cardholderName: cardholderName,
    );
  }

  factory PaymentMethodData.applePay(Map<String, dynamic> token) {
    return PaymentMethodData(type: PaymentMethodType.applePay, token: token);
  }

  factory PaymentMethodData.googlePay(Map<String, dynamic> token) {
    return PaymentMethodData(type: PaymentMethodType.googlePay, token: token);
  }
}

enum PaymentMethodType { card, applePay, googlePay, eft }

class PaymentResult {
  const PaymentResult({
    required this.success,
    required this.paymentIntentId,
    this.transactionId,
    this.status,
    this.error,
  });

  final bool success;
  final String paymentIntentId;
  final String? transactionId;
  final PaymentStatus? status;
  final String? error;
}

class RefundResult {
  const RefundResult({
    required this.success,
    required this.refundId,
    this.amount,
    this.error,
  });

  final bool success;
  final String refundId;
  final double? amount;
  final String? error;
}

enum PaymentStatus {
  pending,
  processing,
  requiresAction,
  succeeded,
  failed,
  cancelled,
  refunded,
}

extension PaymentStatusX on PaymentStatus {
  String get label => switch (this) {
    PaymentStatus.pending => 'Pending',
    PaymentStatus.processing => 'Processing',
    PaymentStatus.requiresAction => 'Requires Action',
    PaymentStatus.succeeded => 'Succeeded',
    PaymentStatus.failed => 'Failed',
    PaymentStatus.cancelled => 'Cancelled',
    PaymentStatus.refunded => 'Refunded',
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// Payment Exception
// ─────────────────────────────────────────────────────────────────────────────

class PaymentException implements Exception {
  const PaymentException(this.message, {this.code, this.details});

  final String message;
  final String? code;
  final dynamic details;

  @override
  String toString() =>
      'PaymentException: $message${code != null ? ' ($code)' : ''}';
}
