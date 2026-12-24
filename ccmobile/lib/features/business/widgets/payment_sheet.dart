import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../data/order_service.dart';
import '../data/payment_service.dart';
import '../data/payment_gateway.dart';
import '../domain/cart.dart';
import '../../../core/widgets/app_sheet.dart';

enum _PayMethod { card, applePay, googlePay, eft }

extension _PayMethodX on _PayMethod {
  String get label => switch (this) {
    _PayMethod.card => 'Card',
    _PayMethod.applePay => 'Apple Pay',
    _PayMethod.googlePay => 'Google Pay',
    _PayMethod.eft => 'EFT',
  };

  IconData get icon => switch (this) {
    _PayMethod.card => Ionicons.cardOutline,
    _PayMethod.applePay => Ionicons.logoApple,
    _PayMethod.googlePay => Ionicons.logoGoogle,
    _PayMethod.eft => Ionicons.businessOutline,
  };
}

/// Shows the payment bottom sheet.
class PaymentSheet {
  static Future<void> show(BuildContext context, Order order) {
    return showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PaymentSheetContent(order: order),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

enum _SheetState { input, processing, success }

class _PaymentSheetContent extends ConsumerStatefulWidget {
  const _PaymentSheetContent({required this.order});
  final Order order;

  @override
  ConsumerState<_PaymentSheetContent> createState() =>
      _PaymentSheetContentState();
}

class _PaymentSheetContentState extends ConsumerState<_PaymentSheetContent>
    with SingleTickerProviderStateMixin {
  _PayMethod _method = _PayMethod.card;
  _SheetState _state = _SheetState.input;
  PaymentIntent? _paymentIntent;
  String? _errorMessage;

  final _cardCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _cvvCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  late final AnimationController _successCtrl;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _successCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _scaleAnim = Tween<double>(
      begin: 0.3,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _successCtrl, curve: Curves.elasticOut));
    _fadeAnim = CurvedAnimation(parent: _successCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _successCtrl.dispose();
    _cardCtrl.dispose();
    _expiryCtrl.dispose();
    _cvvCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    setState(() {
      _state = _SheetState.processing;
      _errorMessage = null;
    });

    try {
      final paymentService = ref.read(paymentServiceProvider);

      // Step 1: Create payment intent (if not already created)
      _paymentIntent ??= await paymentService.createPaymentIntent(
        orderId: widget.order.orderId,
        customerId: widget.order.customerId,
        sellerId: widget.order.sellerId,
        amount: widget.order.total,
        currency: 'USD',
      );

      // Step 2: Process payment based on method
      PaymentResult result;

      switch (_method) {
        case _PayMethod.card:
          // Validate card inputs
          if (_cardCtrl.text.isEmpty ||
              _expiryCtrl.text.isEmpty ||
              _cvvCtrl.text.isEmpty ||
              _nameCtrl.text.isEmpty) {
            throw PaymentException('Please fill in all card details');
          }

          final expiry = _expiryCtrl.text.split('/');
          if (expiry.length != 2) {
            throw PaymentException('Invalid expiry date');
          }

          result = await paymentService.confirmPaymentWithCard(
            paymentIntentId: _paymentIntent!.id,
            orderId: widget.order.orderId,
            cardNumber: _cardCtrl.text.replaceAll(' ', ''),
            expiryMonth: expiry[0].trim(),
            expiryYear: '20${expiry[1].trim()}',
            cvv: _cvvCtrl.text,
            cardholderName: _nameCtrl.text,
          );
          break;

        case _PayMethod.applePay:
          // TODO: Integrate with Apple Pay SDK to get token
          result = await paymentService.processApplePayPayment(
            paymentIntentId: _paymentIntent!.id,
            token: {'mock': 'apple_pay_token'},
          );
          break;

        case _PayMethod.googlePay:
          // TODO: Integrate with Google Pay SDK to get token
          result = await paymentService.processGooglePayPayment(
            paymentIntentId: _paymentIntent!.id,
            token: {'mock': 'google_pay_token'},
          );
          break;

        case _PayMethod.eft:
          // TODO: Handle EFT flow (usually redirects to bank)
          throw PaymentException('EFT payment not yet supported');
      }

      if (!result.success) {
        throw PaymentException(result.error ?? 'Payment failed');
      }

      // Step 3: Update order status to confirmed
      await ref
          .read(orderServiceProvider)
          .updateStatus(widget.order.orderId, OrderStatus.confirmed);

      // Step 4: Show success
      if (mounted) {
        setState(() => _state = _SheetState.success);
        _successCtrl.forward();
      }
    } on PaymentException catch (e) {
      if (mounted) {
        setState(() {
          _state = _SheetState.input;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _SheetState.input;
          _errorMessage = 'Payment failed. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Container(
          color: scheme.surface,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: switch (_state) {
              _SheetState.input => _InputPage(
                key: const ValueKey('input'),
                order: widget.order,
                method: _method,
                onMethodChanged: (m) => setState(() => _method = m),
                cardCtrl: _cardCtrl,
                expiryCtrl: _expiryCtrl,
                cvvCtrl: _cvvCtrl,
                nameCtrl: _nameCtrl,
                onPay: _pay,
                errorMessage: _errorMessage,
              ),
              _SheetState.processing => _ProcessingPage(
                key: const ValueKey('processing'),
                order: widget.order,
              ),
              _SheetState.success => _SuccessPage(
                key: const ValueKey('success'),
                order: widget.order,
                scaleAnim: _scaleAnim,
                fadeAnim: _fadeAnim,
                onDone: () => Navigator.of(context).pop(),
              ),
            },
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Input page
// ─────────────────────────────────────────────────────────────────────────────

class _InputPage extends StatelessWidget {
  const _InputPage({
    super.key,
    required this.order,
    required this.method,
    required this.onMethodChanged,
    required this.cardCtrl,
    required this.expiryCtrl,
    required this.cvvCtrl,
    required this.nameCtrl,
    required this.onPay,
    this.errorMessage,
  });

  final Order order;
  final _PayMethod method;
  final ValueChanged<_PayMethod> onMethodChanged;
  final TextEditingController cardCtrl;
  final TextEditingController expiryCtrl;
  final TextEditingController cvvCtrl;
  final TextEditingController nameCtrl;
  final VoidCallback onPay;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        _Handle(),
        // Header
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [scheme.primary, scheme.secondary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Ionicons.cardOutline,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payment',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  order.sellerName,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              formatCurrency(order.total),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: scheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Error message
        if (errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Ionicons.alertCircleOutline,
                  color: scheme.error,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    errorMessage!,
                    style: TextStyle(color: scheme.error, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],

        // Method selector
        Text(
          'Pay with',
          style: theme.textTheme.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _PayMethod.values.map((m) {
              final sel = m == method;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => onMethodChanged(m),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: sel
                          ? scheme.primary.withValues(alpha: 0.1)
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sel ? scheme.primary : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          m.icon,
                          size: 18,
                          color: sel ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          m.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: sel
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: sel ? scheme.primary : scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 20),

        if (method == _PayMethod.card) ...[
          Text(
            'Card details',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _CardField(
            controller: nameCtrl,
            label: 'Cardholder name',
            hint: 'Jane Smith',
            keyboardType: TextInputType.name,
          ),
          const SizedBox(height: 10),
          _CardField(
            controller: cardCtrl,
            label: 'Card number',
            hint: '4242 4242 4242 4242',
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              _CardNumberFormatter(),
            ],
            maxLength: 19,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _CardField(
                  controller: expiryCtrl,
                  label: 'Expiry',
                  hint: 'MM / YY',
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    _ExpiryFormatter(),
                  ],
                  maxLength: 5,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _CardField(
                  controller: cvvCtrl,
                  label: 'CVV',
                  hint: '•••',
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Ionicons.lockClosedOutline,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                '256-bit encrypted',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(method.icon, size: 32, color: scheme.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        method.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'You\'ll be redirected to complete payment.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),

        // Mini order summary
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              ...order.items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.name} ×${item.quantity}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        formatCurrency(item.price * item.quantity),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Total',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    formatCurrency(order.total),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        FilledButton(
          onPressed: onPay,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Ionicons.lockClosedOutline, size: 18),
              const SizedBox(width: 8),
              Text(
                'Pay ${formatCurrency(order.total)}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Processing page
// ─────────────────────────────────────────────────────────────────────────────

class _ProcessingPage extends StatelessWidget {
  const _ProcessingPage({super.key, required this.order});
  final Order order;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return SizedBox(
      height: 300,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 60,
            height: 60,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Processing payment…',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            formatCurrency(order.total),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Please do not close this screen',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Success page
// ─────────────────────────────────────────────────────────────────────────────

class _SuccessPage extends StatelessWidget {
  const _SuccessPage({
    super.key,
    required this.order,
    required this.scaleAnim,
    required this.fadeAnim,
    required this.onDone,
  });

  final Order order;
  final Animation<double> scaleAnim;
  final Animation<double> fadeAnim;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return FadeTransition(
      opacity: fadeAnim,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Handle(),
            ScaleTransition(
              scale: scaleAnim,
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.success,
                      AppColors.success.withValues(alpha: 0.7),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.success.withValues(alpha: 0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Ionicons.checkmarkSharp,
                  color: Colors.white,
                  size: 46,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Payment successful!',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              formatCurrency(order.total),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.success,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'paid to ${order.sellerName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Order #${order.orderId.length > 6 ? order.orderId.substring(order.orderId.length - 6) : order.orderId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Ionicons.refreshOutline,
                    size: 14,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Status updated to Confirmed',
                    style: TextStyle(
                      color: AppColors.success,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: onDone,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                backgroundColor: AppColors.success,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Done',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card field
// ─────────────────────────────────────────────────────────────────────────────

class _CardField extends StatelessWidget {
  const _CardField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.keyboardType,
    this.inputFormatters,
    this.maxLength,
    this.obscureText = false,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLength;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      maxLength: maxLength,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
    );
  }
}

class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue nv) {
    final d = nv.text.replaceAll(' ', '');
    final buf = StringBuffer();
    for (var i = 0; i < d.length && i < 16; i++) {
      if (i > 0 && i % 4 == 0) buf.write(' ');
      buf.write(d[i]);
    }
    final s = buf.toString();
    return nv.copyWith(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
  }
}

class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue nv) {
    final d = nv.text.replaceAll('/', '').replaceAll(' ', '');
    final buf = StringBuffer();
    for (var i = 0; i < d.length && i < 4; i++) {
      if (i == 2) buf.write('/');
      buf.write(d[i]);
    }
    final s = buf.toString();
    return nv.copyWith(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared handle
// ─────────────────────────────────────────────────────────────────────────────

class _Handle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(top: 12, bottom: 20),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
