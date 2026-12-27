import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/avatar.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../domain/shop_order.dart';
import '../widgets/delivery_location.dart';
import 'demo_payment_screen.dart';

/// Checkout for an order from a business catalog: what is in it, delivery
/// or collection, then on to the payment screen.
class ShopCheckoutScreen extends ConsumerStatefulWidget {
  const ShopCheckoutScreen({super.key, required this.sellerId, required this.items, this.chatId, this.onPaid});
  final String sellerId;
  final List<ShopOrderItem> items;

  /// The chat with the business, when known (else it is opened when paying).
  final String? chatId;

  /// After payment (the catalog empties its cart).
  final VoidCallback? onPaid;

  @override
  ConsumerState<ShopCheckoutScreen> createState() => _ShopCheckoutScreenState();
}

class _ShopCheckoutScreenState extends ConsumerState<ShopCheckoutScreen> {
  bool _delivery = true;
  DeliverySpot? _spot;
  final _notes = TextEditingController();
  String? _addressError;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  double get _total => widget.items.fold(0, (s, i) => s + i.lineTotal);

  void _continue(String sellerName) {
    final spot = _spot;
    if (_delivery && spot == null) {
      setState(() => _addressError = 'Confirm your location or enter where it should be delivered');
      return;
    }
    Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, _, _) => DemoPaymentScreen(
        sellerId: widget.sellerId,
        sellerName: sellerName,
        chatId: widget.chatId,
        items: widget.items,
        deliveryAddress: _delivery ? spot!.address : 'Collect from the business',
        deliveryLat: _delivery ? spot!.lat : null,
        deliveryLng: _delivery ? spot!.lng : null,
        deliveryNotes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        onPaid: widget.onPaid,
      ),
      transitionsBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final profile = ref.watch(userProfileProvider(widget.sellerId)).value;
    final shown = ref.watch(displayNameProvider(widget.sellerId));
    final sellerName = (profile?.business?.name?.trim().isNotEmpty ?? false) ? profile!.business!.name!.trim() : shown;
    final unpriced = widget.items.where((i) => i.unitPrice <= 0).toList();
    final bg = dark ? const Color(0xFF0B0F17) : const Color(0xFFF4F6FA);
    final card = dark ? const Color(0xFF151B26) : Colors.white;

    Widget section(String title, IconData icon, Widget child) => Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(22),
            boxShadow: dark ? null : [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 12),
            child,
          ]),
        );

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('Checkout', style: TextStyle(fontWeight: FontWeight.w700)),
        centerTitle: true,
      ),
      body: ReadableWidth(
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
        children: [
          // Business
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.35)!],
              ),
            ),
            child: Row(children: [
              Avatar(name: sellerName, photoPath: profile?.photoPath, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sellerName, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${widget.items.fold<int>(0, (s, i) => s + i.qty)} items · ${formatCurrency(_total)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
                ]),
              ),
              const Icon(Ionicons.shieldCheckmark, color: Colors.white70),
            ]),
          ),

          section(
            'Your order',
            Ionicons.bagHandleOutline,
            Column(children: [
              for (final i in widget.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: i.imagePath != null
                            ? StorageImage(i.imagePath!, fit: BoxFit.cover)
                            : ColoredBox(color: scheme.primary.withValues(alpha: 0.1), child: Icon(Ionicons.cubeOutline, color: scheme.primary)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('Qty ${i.qty} · ${i.unitPrice > 0 ? formatCurrency(i.unitPrice) : 'Price on request'}',
                            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                      ]),
                    ),
                    Text(formatCurrency(i.lineTotal), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ]),
                ),
              if (unpriced.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${unpriced.length == 1 ? 'One item has' : '${unpriced.length} items have'} no fixed price; the business will tell you the cost in the chat.',
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ),
              Divider(height: 26, color: scheme.outlineVariant.withValues(alpha: 0.6)),
              _Line('Subtotal', formatCurrency(_total)),
              _Line('Delivery', 'Free', valueColor: const Color(0xFF16A34A)),
              _Line('VAT included (15%)', formatCurrency(_total * 15 / 115)),
              const SizedBox(height: 6),
              _Line('Total', formatCurrency(_total), big: true),
            ]),
          ),

          section(
            'Delivery',
            Ionicons.locationOutline,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, icon: Icon(Ionicons.bicycleOutline, size: 18), label: Text('Deliver')),
                  ButtonSegment(value: false, icon: Icon(Ionicons.walkOutline, size: 18), label: Text('Collect')),
                ],
                selected: {_delivery},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() {
                  _delivery = s.first;
                  _addressError = null;
                }),
              ),
              const SizedBox(height: 12),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child: _delivery
                    ? DeliveryLocationField(
                        error: _addressError,
                        onChanged: (spot) => setState(() {
                          _spot = spot;
                          if (spot != null) _addressError = null;
                        }),
                      )
                    : Text('You collect the order from ${sellerName.isEmpty ? 'the business' : sellerName}. They will tell you when it is ready.',
                        style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notes,
                maxLines: 2,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: _input(context, 'Note for the business (optional)', 'Gate code, preferred time…'),
              ),
            ]),
          ),
        ],
      ),
      ),
      bottomNavigationBar: SafeArea(
        child: ReadableWidth(
          child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: () => _continue(sellerName),
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Ionicons.lockClosed, size: 18),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Continue to payment · ${formatCurrency(_total)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ),
        ),
      ),
    );
  }

  static InputDecoration _input(BuildContext context, String label, String hint, {String? error}) {
    final scheme = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: error,
      counterText: '',
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.big = false, this.valueColor});
  final String label;
  final String value;
  final bool big;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
          child: Text(label,
              style: TextStyle(fontSize: big ? 17 : 14, fontWeight: big ? FontWeight.w800 : FontWeight.w500, color: big ? null : scheme.onSurfaceVariant)),
        ),
        Text(value,
            style: TextStyle(
              fontSize: big ? 19 : 14,
              fontWeight: big ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? (big ? scheme.primary : null),
            )),
      ]),
    );
  }
}
