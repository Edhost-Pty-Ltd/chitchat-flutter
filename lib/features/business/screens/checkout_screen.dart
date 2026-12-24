import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/providers/session.dart';
import '../data/cart_repository.dart';
import '../data/order_service.dart';
import '../domain/cart.dart';

/// Premium checkout experience with glassmorphism and smooth animations
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key, this.sellerId, this.chatId});

  final String? sellerId;

  /// The chat this order is attached to — the banner in that chat watches it.
  final String? chatId;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen>
    with SingleTickerProviderStateMixin {
  PaymentMethod _paymentMethod = PaymentMethod.card;
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  late final AnimationController _animController;
  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideUp;
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeIn = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _slideUp = Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
        );
    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _placeOrder() async {
    if (_addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a delivery address')),
      );
      return;
    }

    setState(() => _processing = true);

    final cart = ref.read(cartProvider);
    final cartNotifier = ref.read(cartProvider.notifier);
    final uid = ref.read(meProvider).uid;
    final sellerId = widget.sellerId ?? '';

    try {
      // Fetch the seller's display name from Firestore.
      String sellerName = 'Business';
      if (sellerId.isNotEmpty) {
        try {
          final sellerDoc = await ref
              .read(firestoreProvider)
              .collection('users')
              .doc(sellerId)
              .get();
          sellerName =
              sellerDoc.data()?['displayName'] as String? ??
              sellerDoc.data()?['businessName'] as String? ??
              'Business';
        } catch (_) {}
      }

      final order = Order(
        orderId: const Uuid().v4(),
        customerId: uid,
        sellerId: sellerId,
        sellerName: sellerName,
        items: cart,
        subtotal: cartNotifier.subtotal,
        tax: cartNotifier.tax,
        deliveryFee: cartNotifier.deliveryFee,
        total: cartNotifier.total,
        status: OrderStatus.pending,
        createdAt: DateTime.now(),
        deliveryAddress: _addressController.text.trim(),
        deliveryNotes: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : null,
        // Link to the chat so ChatOrderBanner can find this order.
        chatId: widget.chatId,
      );

      // Save to Firestore — this makes the banner appear in the chat.
      await ref.read(orderServiceProvider).saveOrder(order);

      // Clear cart.
      cartNotifier.clear();

      if (!mounted) return;

      // Show success then navigate back to the chat where the banner now shows.
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _SuccessDialog(order: order),
      );

      if (!mounted) return;
      // Pop the checkout screen; the chat screen is below with the live banner.
      context.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _processing = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not place order: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cart = ref.watch(cartProvider);
    final cartNotifier = ref.read(cartProvider.notifier);

    if (cart.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: const Center(child: Text('Your cart is empty')),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Checkout'),
      ),
      body: Stack(
        children: [
          // Premium gradient background
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.colorScheme.primary.withValues(alpha: 0.1),
                  theme.colorScheme.secondary.withValues(alpha: 0.1),
                  theme.colorScheme.tertiary.withValues(alpha: 0.05),
                ],
              ),
            ),
          ),
          // Content
          FadeTransition(
            opacity: _fadeIn,
            child: SlideTransition(
              position: _slideUp,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Gap.lg,
                  kToolbarHeight + Gap.xl,
                  Gap.lg,
                  Gap.xxxl,
                ),
                children: [
                  // Order summary card
                  _GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.shopping_bag_outlined,
                              color: theme.colorScheme.primary,
                            ),
                            Gap.w8,
                            Text(
                              'Order Summary',
                              style: theme.textTheme.titleLarge,
                            ),
                          ],
                        ),
                        Gap.h16,
                        ...cart.map((item) => _OrderItem(item: item)),
                        const Divider(height: Gap.xl),
                        _PriceRow(
                          label: 'Subtotal',
                          amount: cartNotifier.subtotal,
                        ),
                        _PriceRow(label: 'Tax (15%)', amount: cartNotifier.tax),
                        _PriceRow(
                          label: 'Delivery',
                          amount: cartNotifier.deliveryFee,
                          subtitle: cartNotifier.deliveryFee == 0
                              ? 'Free delivery! 🎉'
                              : null,
                        ),
                        const Divider(height: Gap.lg),
                        _PriceRow(
                          label: 'Total',
                          amount: cartNotifier.total,
                          isTotal: true,
                        ),
                      ],
                    ),
                  ),
                  Gap.h16,
                  // Payment method
                  _GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.payment_rounded,
                              color: theme.colorScheme.primary,
                            ),
                            Gap.w8,
                            Text(
                              'Payment Method',
                              style: theme.textTheme.titleLarge,
                            ),
                          ],
                        ),
                        Gap.h12,
                        ...PaymentMethod.values.map(
                          (method) => _PaymentOption(
                            method: method,
                            selected: _paymentMethod == method,
                            onTap: () =>
                                setState(() => _paymentMethod = method),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Gap.h16,
                  // Delivery details
                  _GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.local_shipping_outlined,
                              color: theme.colorScheme.primary,
                            ),
                            Gap.w8,
                            Text(
                              'Delivery Details',
                              style: theme.textTheme.titleLarge,
                            ),
                          ],
                        ),
                        Gap.h16,
                        TextField(
                          controller: _addressController,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: 'Delivery Address',
                            hintText: 'Street address, city, postal code',
                            filled: true,
                            fillColor: theme.colorScheme.surface.withOpacity(
                              0.5,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(Radii.md),
                            ),
                          ),
                        ),
                        Gap.h12,
                        TextField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'Delivery Notes (Optional)',
                            hintText: 'Any special instructions?',
                            filled: true,
                            fillColor: theme.colorScheme.surface.withOpacity(
                              0.5,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(Radii.md),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Floating action button
          Positioned(
            left: Gap.lg,
            right: Gap.lg,
            bottom: Gap.lg,
            child: _processing
                ? _GlassCard(
                    child: SizedBox(
                      height: 56,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Gap.w12,
                          Text(
                            'Processing payment...',
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  )
                : FilledButton(
                    onPressed: _placeOrder,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.lg),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.lock_outline_rounded),
                        Gap.w8,
                        Text(
                          'Place Order · ${formatCurrency(cartNotifier.total)}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Glassmorphism card effect
class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.xl),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(Gap.lg),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(Radii.xl),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline
                  .withValues(alpha: 0.2),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _OrderItem extends StatelessWidget {
  const _OrderItem({required this.item});

  final CartItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: item.imagePath != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.md),
                    child: Image.network(item.imagePath!, fit: BoxFit.cover),
                  )
                : Icon(
                    Icons.inventory_2_outlined,
                    color: theme.colorScheme.primary,
                  ),
          ),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: theme.textTheme.bodyLarge),
                Text('Qty: ${item.quantity}', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          Text(
            formatCurrency(item.price * item.quantity),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.label,
    required this.amount,
    this.isTotal = false,
    this.subtitle,
  });

  final String label;
  final double amount;
  final bool isTotal;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: isTotal
                    ? theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      )
                    : theme.textTheme.bodyLarge,
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.success,
                  ),
                ),
            ],
          ),
          Text(
            formatCurrency(amount),
            style: isTotal
                ? theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  )
                : theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

class _PaymentOption extends StatelessWidget {
  const _PaymentOption({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Container(
        margin: const EdgeInsets.only(bottom: Gap.sm),
        padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
              : theme.colorScheme.surface.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outline.withValues(alpha: 0.2),
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
            Gap.w12,
            Text(
              method.label,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Success animation dialog
class _SuccessDialog extends StatefulWidget {
  const _SuccessDialog({required this.order});

  final Order order;

  @override
  State<_SuccessDialog> createState() => _SuccessDialogState();
}

class _SuccessDialogState extends State<_SuccessDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
    _rotationAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      child: _GlassCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: _scaleAnimation,
              child: RotationTransition(
                turns: _rotationAnimation,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 50,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            Gap.h24,
            Text(
              'Order Placed!',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Gap.h8,
            Text(
              'Your order has been placed successfully',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            Gap.h8,
            Text(
              'Order #${widget.order.orderId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            Gap.h24,
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
