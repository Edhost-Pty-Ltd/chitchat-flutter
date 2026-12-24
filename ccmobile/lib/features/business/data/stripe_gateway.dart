import 'dart:convert';

import 'package:http/http.dart' as http;

import 'payment_gateway.dart';

/// Stripe payment gateway implementation
///
/// Setup:
/// 1. Add your Stripe publishable key to the app config
/// 2. Set up a backend server to handle payment intents (required for security)
/// 3. Never expose your Stripe secret key in the mobile app
class StripeGateway implements PaymentGateway {
  StripeGateway({required this.backendUrl});

  /// Your backend server URL that handles Stripe payments
  /// Example: https://your-api.com/payments
  final String backendUrl;

  @override
  Future<void> initialize(String apiKey) async {
    // The publishable key is not used client-side; all Stripe operations
    // are proxied through the backend for PCI compliance.
  }

  @override
  Future<PaymentIntent> createPaymentIntent({
    required double amount,
    required String currency,
    required String customerId,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      // Call your backend to create a payment intent
      // NEVER create payment intents directly from the mobile app with your secret key
      final response = await http.post(
        Uri.parse('$backendUrl/create-payment-intent'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'amount': (amount * 100).toInt(), // Stripe uses cents
          'currency': currency.toLowerCase(),
          'customer_id': customerId,
          'metadata': metadata,
        }),
      );

      if (response.statusCode != 200) {
        throw PaymentException(
          'Failed to create payment intent',
          code: 'CREATE_INTENT_FAILED',
          details: response.body,
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PaymentIntent(
        id: data['id'] as String,
        clientSecret: data['client_secret'] as String,
        amount: amount,
        currency: currency,
        status: _mapStripeStatus(data['status'] as String),
      );
    } catch (e) {
      if (e is PaymentException) rethrow;
      throw PaymentException(
        'Network error while creating payment intent',
        details: e,
      );
    }
  }

  @override
  Future<PaymentResult> confirmPayment({
    required String paymentIntentId,
    required PaymentMethodData paymentMethod,
  }) async {
    try {
      // Call your backend to confirm the payment
      final response = await http.post(
        Uri.parse('$backendUrl/confirm-payment'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'payment_intent_id': paymentIntentId,
          'payment_method': _serializePaymentMethod(paymentMethod),
        }),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw PaymentException(
          error['message'] as String? ?? 'Payment confirmation failed',
          code: error['code'] as String?,
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PaymentResult(
        success: data['success'] as bool,
        paymentIntentId: paymentIntentId,
        transactionId: data['transaction_id'] as String?,
        status: _mapStripeStatus(data['status'] as String),
      );
    } catch (e) {
      if (e is PaymentException) rethrow;
      return PaymentResult(
        success: false,
        paymentIntentId: paymentIntentId,
        error: e.toString(),
      );
    }
  }

  @override
  Future<PaymentResult> processApplePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$backendUrl/process-apple-pay'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'payment_intent_id': paymentIntentId,
          'token': token,
        }),
      );

      if (response.statusCode != 200) {
        throw PaymentException('Apple Pay processing failed');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PaymentResult(
        success: data['success'] as bool,
        paymentIntentId: paymentIntentId,
        transactionId: data['transaction_id'] as String?,
        status: _mapStripeStatus(data['status'] as String),
      );
    } catch (e) {
      return PaymentResult(
        success: false,
        paymentIntentId: paymentIntentId,
        error: e.toString(),
      );
    }
  }

  @override
  Future<PaymentResult> processGooglePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$backendUrl/process-google-pay'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'payment_intent_id': paymentIntentId,
          'token': token,
        }),
      );

      if (response.statusCode != 200) {
        throw PaymentException('Google Pay processing failed');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PaymentResult(
        success: data['success'] as bool,
        paymentIntentId: paymentIntentId,
        transactionId: data['transaction_id'] as String?,
        status: _mapStripeStatus(data['status'] as String),
      );
    } catch (e) {
      return PaymentResult(
        success: false,
        paymentIntentId: paymentIntentId,
        error: e.toString(),
      );
    }
  }

  @override
  Future<RefundResult> refundPayment({
    required String paymentIntentId,
    double? amount,
    String? reason,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$backendUrl/refund-payment'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'payment_intent_id': paymentIntentId,
          if (amount != null) 'amount': (amount * 100).toInt(),
          if (reason != null) 'reason': reason,
        }),
      );

      if (response.statusCode != 200) {
        throw PaymentException('Refund failed');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RefundResult(
        success: data['success'] as bool,
        refundId: data['refund_id'] as String,
        amount: data['amount'] != null
            ? (data['amount'] as num).toDouble() / 100
            : null,
      );
    } catch (e) {
      return RefundResult(success: false, refundId: '', error: e.toString());
    }
  }

  @override
  Future<PaymentStatus> getPaymentStatus(String paymentIntentId) async {
    try {
      final response = await http.get(
        Uri.parse('$backendUrl/payment-status/$paymentIntentId'),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode != 200) {
        throw PaymentException('Failed to get payment status');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return _mapStripeStatus(data['status'] as String);
    } catch (e) {
      throw PaymentException('Failed to retrieve payment status', details: e);
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  PaymentStatus _mapStripeStatus(String status) {
    return switch (status) {
      'requires_payment_method' => PaymentStatus.pending,
      'requires_confirmation' => PaymentStatus.pending,
      'requires_action' => PaymentStatus.requiresAction,
      'processing' => PaymentStatus.processing,
      'requires_capture' => PaymentStatus.processing,
      'succeeded' => PaymentStatus.succeeded,
      'canceled' => PaymentStatus.cancelled,
      'failed' => PaymentStatus.failed,
      _ => PaymentStatus.pending,
    };
  }

  Map<String, dynamic> _serializePaymentMethod(PaymentMethodData method) {
    return {
      'type': method.type.name,
      if (method.cardNumber != null) 'card_number': method.cardNumber,
      if (method.expiryMonth != null) 'exp_month': method.expiryMonth,
      if (method.expiryYear != null) 'exp_year': method.expiryYear,
      if (method.cvv != null) 'cvc': method.cvv,
      if (method.cardholderName != null)
        'cardholder_name': method.cardholderName,
      if (method.token != null) 'token': method.token,
    };
  }
}

/// Mock payment gateway for testing
/// Always succeeds after a delay
class MockPaymentGateway implements PaymentGateway {
  @override
  Future<void> initialize(String apiKey) async {
    await Future.delayed(const Duration(milliseconds: 100));
  }

  @override
  Future<PaymentIntent> createPaymentIntent({
    required double amount,
    required String currency,
    required String customerId,
    Map<String, dynamic>? metadata,
  }) async {
    await Future.delayed(const Duration(milliseconds: 500));
    return PaymentIntent(
      id: 'pi_mock_${DateTime.now().millisecondsSinceEpoch}',
      clientSecret: 'mock_secret_${DateTime.now().millisecondsSinceEpoch}',
      amount: amount,
      currency: currency,
      status: PaymentStatus.pending,
    );
  }

  @override
  Future<PaymentResult> confirmPayment({
    required String paymentIntentId,
    required PaymentMethodData paymentMethod,
  }) async {
    await Future.delayed(const Duration(seconds: 2));
    return PaymentResult(
      success: true,
      paymentIntentId: paymentIntentId,
      transactionId: 'txn_mock_${DateTime.now().millisecondsSinceEpoch}',
      status: PaymentStatus.succeeded,
    );
  }

  @override
  Future<PaymentResult> processApplePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    await Future.delayed(const Duration(seconds: 2));
    return PaymentResult(
      success: true,
      paymentIntentId: paymentIntentId,
      transactionId: 'txn_apple_${DateTime.now().millisecondsSinceEpoch}',
      status: PaymentStatus.succeeded,
    );
  }

  @override
  Future<PaymentResult> processGooglePay({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    await Future.delayed(const Duration(seconds: 2));
    return PaymentResult(
      success: true,
      paymentIntentId: paymentIntentId,
      transactionId: 'txn_google_${DateTime.now().millisecondsSinceEpoch}',
      status: PaymentStatus.succeeded,
    );
  }

  @override
  Future<RefundResult> refundPayment({
    required String paymentIntentId,
    double? amount,
    String? reason,
  }) async {
    await Future.delayed(const Duration(seconds: 1));
    return RefundResult(
      success: true,
      refundId: 'rfnd_mock_${DateTime.now().millisecondsSinceEpoch}',
      amount: amount,
    );
  }

  @override
  Future<PaymentStatus> getPaymentStatus(String paymentIntentId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    return PaymentStatus.succeeded;
  }
}
