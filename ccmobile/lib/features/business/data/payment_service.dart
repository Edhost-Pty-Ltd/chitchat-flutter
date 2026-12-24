import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import 'payment_gateway.dart';
import 'stripe_gateway.dart';

/// Payment transaction model
class PaymentTransaction {
  const PaymentTransaction({
    required this.transactionId,
    required this.orderId,
    required this.customerId,
    required this.sellerId,
    required this.amount,
    required this.currency,
    required this.paymentMethod,
    required this.status,
    required this.createdAt,
    this.paymentIntentId,
    this.error,
    this.metadata,
  });

  final String transactionId;
  final String orderId;
  final String customerId;
  final String sellerId;
  final double amount;
  final String currency;
  final String paymentMethod;
  final PaymentStatus status;
  final DateTime createdAt;
  final String? paymentIntentId;
  final String? error;
  final Map<String, dynamic>? metadata;

  Map<String, dynamic> toMap() {
    return {
      'transactionId': transactionId,
      'orderId': orderId,
      'customerId': customerId,
      'sellerId': sellerId,
      'amount': amount,
      'currency': currency,
      'paymentMethod': paymentMethod,
      'status': status.name,
      'createdAt': Timestamp.fromDate(createdAt),
      if (paymentIntentId != null) 'paymentIntentId': paymentIntentId,
      if (error != null) 'error': error,
      if (metadata != null) 'metadata': metadata,
    };
  }

  factory PaymentTransaction.fromMap(Map<String, dynamic> map) {
    return PaymentTransaction(
      transactionId: map['transactionId'] as String,
      orderId: map['orderId'] as String,
      customerId: map['customerId'] as String,
      sellerId: map['sellerId'] as String,
      amount: (map['amount'] as num).toDouble(),
      currency: map['currency'] as String,
      paymentMethod: map['paymentMethod'] as String,
      status: PaymentStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => PaymentStatus.pending,
      ),
      createdAt: (map['createdAt'] as Timestamp).toDate(),
      paymentIntentId: map['paymentIntentId'] as String?,
      error: map['error'] as String?,
      metadata: map['metadata'] as Map<String, dynamic>?,
    );
  }
}

/// Service for handling payments
class PaymentService {
  PaymentService(this._db, this._gateway);

  final FirebaseFirestore _db;
  final PaymentGateway _gateway;

  CollectionReference<Map<String, dynamic>> get _transactions =>
      _db.collection('payment_transactions');

  // ── Payment Flow ───────────────────────────────────────────────────────────

  /// Create a payment intent (step 1)
  Future<PaymentIntent> createPaymentIntent({
    required String orderId,
    required String customerId,
    required String sellerId,
    required double amount,
    String currency = 'USD',
  }) async {
    try {
      final intent = await _gateway.createPaymentIntent(
        amount: amount,
        currency: currency,
        customerId: customerId,
        metadata: {
          'order_id': orderId,
          'seller_id': sellerId,
        },
      );

      // Save transaction record
      await _saveTransaction(
        PaymentTransaction(
          transactionId: intent.id,
          orderId: orderId,
          customerId: customerId,
          sellerId: sellerId,
          amount: amount,
          currency: currency,
          paymentMethod: 'pending',
          status: intent.status,
          createdAt: DateTime.now(),
          paymentIntentId: intent.id,
        ),
      );

      return intent;
    } catch (e) {
      throw PaymentException('Failed to create payment intent', details: e);
    }
  }

  /// Confirm payment with card (step 2)
  Future<PaymentResult> confirmPaymentWithCard({
    required String paymentIntentId,
    required String orderId,
    required String cardNumber,
    required String expiryMonth,
    required String expiryYear,
    required String cvv,
    required String cardholderName,
  }) async {
    try {
      final result = await _gateway.confirmPayment(
        paymentIntentId: paymentIntentId,
        paymentMethod: PaymentMethodData.card(
          cardNumber: cardNumber,
          expiryMonth: expiryMonth,
          expiryYear: expiryYear,
          cvv: cvv,
          cardholderName: cardholderName,
        ),
      );

      // Update transaction
      await _updateTransaction(
        paymentIntentId,
        status: result.status ?? PaymentStatus.failed,
        paymentMethod: 'card',
        error: result.error,
      );

      return result;
    } catch (e) {
      await _updateTransaction(
        paymentIntentId,
        status: PaymentStatus.failed,
        error: e.toString(),
      );
      rethrow;
    }
  }

  /// Process Apple Pay payment
  Future<PaymentResult> processApplePayPayment({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    try {
      final result = await _gateway.processApplePay(
        paymentIntentId: paymentIntentId,
        token: token,
      );

      await _updateTransaction(
        paymentIntentId,
        status: result.status ?? PaymentStatus.failed,
        paymentMethod: 'apple_pay',
        error: result.error,
      );

      return result;
    } catch (e) {
      await _updateTransaction(
        paymentIntentId,
        status: PaymentStatus.failed,
        error: e.toString(),
      );
      rethrow;
    }
  }

  /// Process Google Pay payment
  Future<PaymentResult> processGooglePayPayment({
    required String paymentIntentId,
    required Map<String, dynamic> token,
  }) async {
    try {
      final result = await _gateway.processGooglePay(
        paymentIntentId: paymentIntentId,
        token: token,
      );

      await _updateTransaction(
        paymentIntentId,
        status: result.status ?? PaymentStatus.failed,
        paymentMethod: 'google_pay',
        error: result.error,
      );

      return result;
    } catch (e) {
      await _updateTransaction(
        paymentIntentId,
        status: PaymentStatus.failed,
        error: e.toString(),
      );
      rethrow;
    }
  }

  /// Request refund for a payment
  Future<RefundResult> refundPayment({
    required String transactionId,
    double? amount,
    String? reason,
  }) async {
    final txn = await getTransaction(transactionId);
    if (txn == null) {
      throw PaymentException('Transaction not found');
    }

    if (txn.paymentIntentId == null) {
      throw PaymentException('No payment intent found for this transaction');
    }

    final result = await _gateway.refundPayment(
      paymentIntentId: txn.paymentIntentId!,
      amount: amount,
      reason: reason,
    );

    if (result.success) {
      await _updateTransaction(
        transactionId,
        status: PaymentStatus.refunded,
      );
    }

    return result;
  }

  // ── Queries ────────────────────────────────────────────────────────────────

  /// Get transaction by ID
  Future<PaymentTransaction?> getTransaction(String transactionId) async {
    final doc = await _transactions.doc(transactionId).get();
    if (!doc.exists) return null;
    return PaymentTransaction.fromMap(doc.data()!);
  }

  /// Get all transactions for an order
  Stream<List<PaymentTransaction>> watchOrderTransactions(String orderId) {
    return _transactions
        .where('orderId', isEqualTo: orderId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => PaymentTransaction.fromMap(doc.data()))
            .toList());
  }

  /// Get all transactions for a user
  Stream<List<PaymentTransaction>> watchUserTransactions(String userId) {
    return _transactions
        .where('customerId', isEqualTo: userId)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => PaymentTransaction.fromMap(doc.data()))
            .toList());
  }

  /// Get seller's received payments
  Stream<List<PaymentTransaction>> watchSellerTransactions(String sellerId) {
    return _transactions
        .where('sellerId', isEqualTo: sellerId)
        .where('status', isEqualTo: PaymentStatus.succeeded.name)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => PaymentTransaction.fromMap(doc.data()))
            .toList());
  }

  // ── Private helpers ────────────────────────────────────────────────────────

  Future<void> _saveTransaction(PaymentTransaction transaction) async {
    await _transactions
        .doc(transaction.transactionId)
        .set(transaction.toMap());
  }

  Future<void> _updateTransaction(
    String transactionId, {
    PaymentStatus? status,
    String? paymentMethod,
    String? error,
  }) async {
    final updates = <String, dynamic>{};
    if (status != null) updates['status'] = status.name;
    if (paymentMethod != null) updates['paymentMethod'] = paymentMethod;
    if (error != null) updates['error'] = error;

    if (updates.isNotEmpty) {
      await _transactions.doc(transactionId).update(updates);
    }
  }
}

// ── Providers ──────────────────────────────────────────────────────────────

/// Payment gateway provider
/// Switch between Mock and Stripe based on environment
final paymentGatewayProvider = Provider<PaymentGateway>((ref) {
  // TODO: Use real Stripe gateway in production
  // return StripeGateway(backendUrl: 'https://your-api.com/payments');
  
  // For now, use mock gateway for testing
  return MockPaymentGateway();
});

/// Payment service provider
final paymentServiceProvider = Provider<PaymentService>((ref) {
  return PaymentService(
    ref.watch(firestoreProvider),
    ref.watch(paymentGatewayProvider),
  );
});

/// Watch transactions for an order
final orderTransactionsProvider =
    StreamProvider.autoDispose.family<List<PaymentTransaction>, String>(
  (ref, orderId) {
    return ref.watch(paymentServiceProvider).watchOrderTransactions(orderId);
  },
);

/// Watch transactions for current user
final userTransactionsProvider =
    StreamProvider.autoDispose.family<List<PaymentTransaction>, String>(
  (ref, userId) {
    return ref.watch(paymentServiceProvider).watchUserTransactions(userId);
  },
);

/// Watch received payments for a seller
final sellerTransactionsProvider =
    StreamProvider.autoDispose.family<List<PaymentTransaction>, String>(
  (ref, sellerId) {
    return ref.watch(paymentServiceProvider).watchSellerTransactions(sellerId);
  },
);
