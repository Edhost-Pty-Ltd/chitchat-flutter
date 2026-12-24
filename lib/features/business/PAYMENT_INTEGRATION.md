# Payment Integration Guide

This guide explains how to integrate real payment processing into the ChitChat business features.

## Overview

The payment system is built with:
- **Abstract Gateway Interface**: Switch between payment providers easily
- **Stripe Integration**: Ready-to-use Stripe implementation
- **Mock Gateway**: For testing without real payments
- **Transaction Tracking**: All payments stored in Firestore
- **Payment History**: View past transactions

## Architecture

```
┌─────────────────────┐
│  Payment Sheet UI   │
└──────────┬──────────┘
           │
           ▼
┌─────────────────────┐
│  Payment Service    │  ← Riverpod Provider
└──────────┬──────────┘
           │
           ▼
┌─────────────────────┐
│  Payment Gateway    │  ← Abstract Interface
└──────────┬──────────┘
           │
      ┌────┴────┐
      │         │
      ▼         ▼
┌─────────┐ ┌─────────┐
│ Stripe  │ │  Mock   │
└─────────┘ └─────────┘
```

## Files

### Core
- `payment_gateway.dart` - Abstract payment gateway interface
- `payment_service.dart` - Service layer with Firestore integration
- `stripe_gateway.dart` - Stripe implementation + Mock gateway

### UI
- `payment_sheet.dart` - Payment bottom sheet with card input
- `payment_history_screen.dart` - Transaction history screen
- `chat_order_banner.dart` - Triggers payment flow

## Quick Start

### 1. Using Mock Gateway (Testing)

The app currently uses `MockPaymentGateway` which simulates payments without real charges.

```dart
// In payment_service.dart (line 220)
final paymentGatewayProvider = Provider<PaymentGateway>((ref) {
  return MockPaymentGateway(); // ✅ Current setup
});
```

**Features:**
- ✅ Instant testing
- ✅ No API keys needed
- ✅ Always succeeds after 2s delay
- ✅ Transaction records still saved

### 2. Switch to Stripe

#### Prerequisites
1. Create a Stripe account at https://stripe.com
2. Get your **Publishable Key** (starts with `pk_`)
3. Set up a backend server (see Backend Setup below)

#### Update Provider

```dart
// In payment_service.dart
final paymentGatewayProvider = Provider<PaymentGateway>((ref) {
  return StripeGateway(
    backendUrl: 'https://your-backend-api.com/payments',
  );
});
```

#### Add Dependencies

```yaml
# pubspec.yaml
dependencies:
  http: ^1.1.0  # Already included
```

## Backend Setup (Required for Stripe)

### Why Backend?

**🔒 Security:** Never expose your Stripe Secret Key in mobile apps.

The mobile app only:
- Collects payment details
- Calls your backend
- Displays results

Your backend:
- Creates payment intents
- Processes payments
- Handles webhooks

### Backend Endpoints

Your backend needs these endpoints:

#### 1. Create Payment Intent

```
POST /create-payment-intent
```

**Request:**
```json
{
  "amount": 2000,  // cents
  "currency": "usd",
  "customer_id": "user123",
  "metadata": {
    "order_id": "order_abc",
    "seller_id": "seller_xyz"
  }
}
```

**Response:**
```json
{
  "id": "pi_abc123",
  "client_secret": "pi_abc123_secret_xyz",
  "status": "requires_payment_method"
}
```

#### 2. Confirm Payment

```
POST /confirm-payment
```

**Request:**
```json
{
  "payment_intent_id": "pi_abc123",
  "payment_method": {
    "type": "card",
    "card_number": "4242424242424242",
    "exp_month": "12",
    "exp_year": "2025",
    "cvc": "123",
    "cardholder_name": "John Doe"
  }
}
```

**Response:**
```json
{
  "success": true,
  "transaction_id": "ch_abc123",
  "status": "succeeded"
}
```

#### 3. Process Apple Pay

```
POST /process-apple-pay
```

**Request:**
```json
{
  "payment_intent_id": "pi_abc123",
  "token": { /* Apple Pay token */ }
}
```

#### 4. Process Google Pay

```
POST /process-google-pay
```

**Request:**
```json
{
  "payment_intent_id": "pi_abc123",
  "token": { /* Google Pay token */ }
}
```

#### 5. Refund Payment

```
POST /refund-payment
```

**Request:**
```json
{
  "payment_intent_id": "pi_abc123",
  "amount": 1000,  // Optional, omit for full refund
  "reason": "requested_by_customer"
}
```

#### 6. Get Payment Status

```
GET /payment-status/:payment_intent_id
```

**Response:**
```json
{
  "status": "succeeded"
}
```

### Sample Backend (Node.js + Stripe)

```javascript
// server.js
const express = require('express');
const stripe = require('stripe')('sk_test_YOUR_SECRET_KEY');
const app = express();

app.use(express.json());

// Create payment intent
app.post('/create-payment-intent', async (req, res) => {
  try {
    const { amount, currency, customer_id, metadata } = req.body;
    
    const paymentIntent = await stripe.paymentIntents.create({
      amount,
      currency,
      customer: customer_id,
      metadata,
    });
    
    res.json({
      id: paymentIntent.id,
      client_secret: paymentIntent.client_secret,
      status: paymentIntent.status,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Confirm payment
app.post('/confirm-payment', async (req, res) => {
  try {
    const { payment_intent_id, payment_method } = req.body;
    
    // Create payment method
    const pm = await stripe.paymentMethods.create({
      type: 'card',
      card: {
        number: payment_method.card_number,
        exp_month: payment_method.exp_month,
        exp_year: payment_method.exp_year,
        cvc: payment_method.cvc,
      },
    });
    
    // Confirm payment intent
    const paymentIntent = await stripe.paymentIntents.confirm(
      payment_intent_id,
      { payment_method: pm.id }
    );
    
    res.json({
      success: paymentIntent.status === 'succeeded',
      transaction_id: paymentIntent.latest_charge,
      status: paymentIntent.status,
    });
  } catch (error) {
    res.status(500).json({ 
      success: false,
      message: error.message,
      code: error.code,
    });
  }
});

// Refund
app.post('/refund-payment', async (req, res) => {
  try {
    const { payment_intent_id, amount, reason } = req.body;
    
    const paymentIntent = await stripe.paymentIntents.retrieve(payment_intent_id);
    const refund = await stripe.refunds.create({
      charge: paymentIntent.latest_charge,
      amount,
      reason,
    });
    
    res.json({
      success: true,
      refund_id: refund.id,
      amount: refund.amount,
    });
  } catch (error) {
    res.status(500).json({ 
      success: false,
      error: error.message,
    });
  }
});

// Get status
app.get('/payment-status/:id', async (req, res) => {
  try {
    const paymentIntent = await stripe.paymentIntents.retrieve(req.params.id);
    res.json({ status: paymentIntent.status });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.listen(3000, () => console.log('Server running on port 3000'));
```

## Payment Flow

### Complete Flow

```
1. User taps "Pay now" button
   └─> Opens PaymentSheet

2. User enters card details
   └─> Validates inputs

3. User taps "Pay" button
   └─> Creates PaymentIntent
       └─> Calls backend: POST /create-payment-intent
           └─> Returns payment_intent_id

4. Confirms payment
   └─> Calls backend: POST /confirm-payment
       └─> Processes with Stripe
           └─> Returns success/failure

5. Updates order status
   └─> Sets order to "confirmed"
       └─> Saves transaction record

6. Shows success animation
   └─> User taps "Done"
       └─> Closes sheet
```

### Error Handling

The system handles:
- ❌ Invalid card details
- ❌ Insufficient funds
- ❌ Network errors
- ❌ Backend errors
- ❌ Gateway failures

Errors are displayed in the payment sheet with retry option.

## Payment Methods

### Currently Supported

#### ✅ Card Payment
- Visa, Mastercard, Amex
- Real-time validation
- PCI compliant (via backend)

#### 🚧 Apple Pay (Needs SDK Integration)
- Requires Apple Pay setup
- Native iOS integration
- Token-based payment

#### 🚧 Google Pay (Needs SDK Integration)
- Requires Google Pay setup
- Native Android integration
- Token-based payment

#### ⏳ EFT (Coming Soon)
- Bank transfer
- Redirect flow

### Adding Apple Pay

1. Add `pay` package:
```yaml
dependencies:
  pay: ^2.0.0
```

2. Configure Apple Pay in Xcode
3. Update payment flow:

```dart
// In payment_sheet.dart
case _PayMethod.applePay:
  final token = await _getApplePayToken();
  result = await paymentService.processApplePayPayment(
    paymentIntentId: _paymentIntent!.id,
    token: token,
  );
```

## Firestore Schema

### Collection: `payment_transactions`

```json
{
  "transactionId": "pi_abc123",
  "orderId": "order_123",
  "customerId": "user_123",
  "sellerId": "seller_456",
  "amount": 29.99,
  "currency": "USD",
  "paymentMethod": "card",
  "status": "succeeded",
  "createdAt": Timestamp,
  "paymentIntentId": "pi_abc123",
  "error": null,
  "metadata": {}
}
```

### Indexes Required

Create these in Firebase Console → Firestore → Indexes:

1. **User transactions**
   - Collection: `payment_transactions`
   - Fields: `customerId` (Ascending), `createdAt` (Descending)

2. **Order transactions**
   - Collection: `payment_transactions`
   - Fields: `orderId` (Ascending), `createdAt` (Descending)

3. **Seller payments**
   - Collection: `payment_transactions`
   - Fields: `sellerId` (Ascending), `status` (Ascending), `createdAt` (Descending)

## Testing

### Test Cards (Stripe)

| Card Number         | Description          |
|---------------------|----------------------|
| 4242 4242 4242 4242 | Success              |
| 4000 0000 0000 9995 | Insufficient funds   |
| 4000 0000 0000 0002 | Declined             |
| 4000 0025 0000 3155 | Requires action      |

**Expiry:** Any future date  
**CVV:** Any 3 digits

### Mock Gateway

Always succeeds:
- Amount: Any
- Card: Any
- Delay: 2 seconds

## UI Components

### Payment Sheet
- **Location:** `payment_sheet.dart`
- **Trigger:** "Pay now" button in `ChatOrderBanner`
- **States:** Input → Processing → Success
- **Features:**
  - Card input with formatting
  - Payment method selector
  - Order summary
  - Error display
  - Success animation

### Payment History
- **Location:** `payment_history_screen.dart`
- **Route:** Add to router
- **Features:**
  - Transaction list
  - Status badges
  - Detail view
  - Empty state

## Security Best Practices

### ✅ DO
- Use HTTPS for all backend calls
- Keep Secret Key on backend only
- Validate all inputs
- Use payment tokens for wallets
- Log all transactions
- Implement retry logic
- Handle webhooks

### ❌ DON'T
- Store card numbers in app
- Expose Secret Key
- Trust client-side validation only
- Skip error handling
- Process payments client-side

## Troubleshooting

### "Payment failed"
- Check backend is running
- Verify API endpoints
- Check Stripe keys
- Review backend logs

### "Network error"
- Check internet connection
- Verify backend URL
- Check CORS settings

### "Invalid card"
- Use test card numbers
- Check expiry format (MM/YY)
- Verify CVV is 3-4 digits

## Next Steps

1. **Switch to real gateway**
   - Set up backend
   - Get Stripe keys
   - Update provider

2. **Add Apple Pay**
   - Install SDK
   - Configure Xcode
   - Implement token flow

3. **Add Google Pay**
   - Install SDK
   - Configure Android
   - Implement token flow

4. **Set up webhooks**
   - Handle payment.succeeded
   - Handle payment.failed
   - Update order status

5. **Add payment history route**
   - Register in router
   - Add navigation link
   - Test transaction list

## Support

For issues:
- Stripe: https://stripe.com/docs
- Flutter payments: https://pub.dev/packages/pay
- ChitChat: Check `/features/business/` code

---

**Current Status:** ✅ Mock payments working, ready for Stripe integration
