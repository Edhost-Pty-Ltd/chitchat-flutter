import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../auth/providers/session.dart';
import '../../chats/data/chat_repository.dart';
import '../data/shop_orders.dart';
import '../domain/shop_order.dart';
import '../widgets/order_receipt.dart';

enum _Method { card, applePay, googlePay }

enum _Phase { input, processing, success, receipt }

/// The payment step. A demo for now: nothing is charged, but it looks and
/// behaves like the real thing (card form with a live card, Apple Pay /
/// Google Pay), then a processing ring, a tick and the receipt printing out.
/// Paying saves the order and posts its card in the chat with the business.
class DemoPaymentScreen extends ConsumerStatefulWidget {
  const DemoPaymentScreen({
    super.key,
    required this.sellerId,
    required this.sellerName,
    required this.items,
    this.chatId,
    this.deliveryAddress,
    this.deliveryLat,
    this.deliveryLng,
    this.deliveryNotes,
    this.onPaid,
  });
  final double? deliveryLat;
  final double? deliveryLng;
  final String sellerId;
  final String sellerName;
  final List<ShopOrderItem> items;
  final String? chatId;
  final String? deliveryAddress;
  final String? deliveryNotes;
  final VoidCallback? onPaid;

  @override
  ConsumerState<DemoPaymentScreen> createState() => _DemoPaymentScreenState();
}

class _DemoPaymentScreenState extends ConsumerState<DemoPaymentScreen> with TickerProviderStateMixin {
  _Method _method = _Method.card;
  _Phase _phase = _Phase.input;
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _expiry = TextEditingController();
  final _cvv = TextEditingController();
  final _cvvFocus = FocusNode();
  String? _error;
  ShopOrder? _order;
  String _step = 'Securing your payment…';

  /// Seconds until the chat opens again (after the receipt).
  int? _back;

  late final _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final _tick = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final _print = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  double get _total => widget.items.fold(0, (s, i) => s + i.lineTotal);

  @override
  void initState() {
    super.initState();
    _cvvFocus.addListener(() => _cvvFocus.hasFocus ? _flip.forward() : _flip.reverse());
    for (final c in [_number, _name, _expiry, _cvv]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_number, _name, _expiry, _cvv]) {
      c.dispose();
    }
    _cvvFocus.dispose();
    _flip.dispose();
    _spin.dispose();
    _tick.dispose();
    _print.dispose();
    super.dispose();
  }

  String get _digits => _number.text.replaceAll(RegExp(r'\D'), '');

  String? _validate() {
    if (_method != _Method.card) return null;
    if (_digits.length < 15) return 'Enter the full card number';
    final exp = RegExp(r'^(\d{2})/(\d{2})$').firstMatch(_expiry.text);
    if (exp == null) return 'Enter the expiry date as MM/YY';
    final month = int.parse(exp.group(1)!);
    final year = 2000 + int.parse(exp.group(2)!);
    final now = DateTime.now();
    if (month < 1 || month > 12 || DateTime(year, month + 1).isBefore(DateTime(now.year, now.month))) {
      return 'This card has expired';
    }
    if (_cvv.text.length < 3) return 'Enter the 3-digit security code';
    if (_name.text.trim().length < 2) return 'Enter the name on the card';
    return null;
  }

  void _useTestCard() {
    _number.text = '4242 4242 4242 4242';
    _expiry.text = '12/${(DateTime.now().year + 3) % 100}';
    _cvv.text = '123';
    _name.text = ref.read(meProvider).bestName;
    setState(() => _error = null);
  }

  Future<void> _pay() async {
    final error = _validate();
    if (error != null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = error);
      return;
    }
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    setState(() {
      _error = null;
      _phase = _Phase.processing;
      _step = 'Securing your payment…';
    });
    _spin.repeat();
    final me = ref.read(meProvider);
    final payment = ShopPayment(
      method: _method.name,
      reference: ShopOrders.newReference(),
      last4: _method == _Method.card ? _digits.substring(_digits.length - 4) : null,
    );
    try {
      // The steps a real payment shows, while the order is saved.
      final steps = () async {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (mounted) setState(() => _step = 'Confirming with your bank…');
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (mounted) setState(() => _step = 'Sending your order…');
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }();
      final chatId = widget.chatId ?? await ref.read(chatRepositoryProvider).openDirectChat(widget.sellerId);
      final order = await ref.read(shopOrdersProvider).place(
            chatId: chatId,
            customerId: me.uid,
            customerName: me.bestName,
            sellerId: widget.sellerId,
            sellerName: widget.sellerName,
            items: widget.items,
            payment: payment,
            deliveryAddress: widget.deliveryAddress,
            deliveryLat: widget.deliveryLat,
            deliveryLng: widget.deliveryLng,
            deliveryNotes: widget.deliveryNotes,
          );
      await steps;
      if (!mounted) return;
      widget.onPaid?.call();
      _spin.stop();
      HapticFeedback.heavyImpact();
      setState(() {
        _order = order;
        _phase = _Phase.success;
      });
      await _tick.forward();
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted) return;
      setState(() => _phase = _Phase.receipt);
      await _print.forward();
      // The receipt stays 3 seconds, counting down, then back to the chat.
      for (var i = 3; i > 0; i--) {
        if (!mounted) return;
        setState(() => _back = i);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (mounted) _done();
    } catch (e) {
      _spin.stop();
      if (!mounted) return;
      setState(() {
        _phase = _Phase.input;
        _error = AppException.from(e).message;
      });
    }
  }

  /// Back to the chat with the business, keeping the way back from it.
  /// Catalog, checkout and this screen are pushed on top of a router page
  /// (the chat, or the profile the catalog was opened from): close them
  /// down to that page; from a profile, open the chat on top of it.
  void _done() {
    final chatId = _order?.chatId;
    final router = GoRouter.of(context);
    Navigator.of(context).popUntil((r) => r.isFirst || r.settings is Page);
    if (chatId != null && widget.chatId == null) router.push(Routes.chat(chatId));
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0B1020);
    return PopScope(
      canPop: _phase == _Phase.input,
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(children: [
          // Soft colour glows
          const Positioned(top: -120, left: -80, child: _Glow(color: Color(0xFF6366F1), size: 320)),
          const Positioned(bottom: -140, right: -100, child: _Glow(color: Color(0xFF10B981), size: 340)),
          SafeArea(
            // Desktop and wide windows: a centred payment column.
            child: ReadableWidth(
              maxWidth: 480,
              child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: child),
              ),
              child: switch (_phase) {
                _Phase.input => KeyedSubtree(key: const ValueKey('input'), child: _input(context)),
                _Phase.processing => KeyedSubtree(key: const ValueKey('processing'), child: _processing()),
                _Phase.success => KeyedSubtree(key: const ValueKey('success'), child: _success()),
                _Phase.receipt => KeyedSubtree(key: const ValueKey('receipt'), child: _receipt()),
              },
            ),
            ),
          ),
        ]),
      ),
    );
  }

  // ── Input ──

  Widget _input(BuildContext context) {
    final methods = [
      _Method.card,
      if (PlatformInfo.isIOS || PlatformInfo.isMacOS) _Method.applePay,
      if (PlatformInfo.isAndroid) _Method.googlePay,
    ];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
        child: Row(children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Ionicons.chevronDown, color: Colors.white),
          ),
          const Expanded(
            child: Text('Payment', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: const Color(0x33F59E0B), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0x66F59E0B))),
            child: const Text('DEMO', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
          ),
        ]),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            // Amount
            const SizedBox(height: 6),
            Text('Pay ${widget.sellerName}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 14, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Text(formatCurrency(_total), textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -1)),
            const SizedBox(height: 18),

            // Methods
            Row(children: [
              for (final m in methods)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _MethodTile(
                      method: m,
                      selected: _method == m,
                      onTap: () => setState(() {
                        _method = m;
                        _error = null;
                      }),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 20),

            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: _method == _Method.card ? _cardForm() : _walletInfo(),
            ),

            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0x26EF4444), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Icon(Ionicons.alertCircle, color: Color(0xFFF87171), size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13.5))),
                ]),
              ),
            ],
            const SizedBox(height: 18),
            const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Ionicons.lockClosed, size: 13, color: Colors.white38),
              SizedBox(width: 6),
              Flexible(child: Text('Encrypted · Demo mode: no money is charged', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38, fontSize: 12))),
            ]),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: _PayButton(
          label: switch (_method) {
            _Method.applePay => 'Pay with Apple Pay',
            _Method.googlePay => 'Pay with Google Pay',
            _Method.card => 'Pay ${formatCurrency(_total)}',
          },
          icon: switch (_method) {
            _Method.applePay => Ionicons.logoApple,
            _Method.googlePay => Ionicons.logoGoogle,
            _Method.card => Ionicons.lockClosed,
          },
          onTap: _pay,
        ),
      ),
    ]);
  }

  Widget _cardForm() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AnimatedBuilder(
          animation: _flip,
          builder: (_, _) {
            final angle = _flip.value * math.pi;
            final back = angle > math.pi / 2;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: back
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(math.pi),
                      child: _CardBack(cvv: _cvv.text),
                    )
                  : _CardFront(number: _digits, name: _name.text, expiry: _expiry.text),
            );
          },
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _useTestCard,
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFA5B4FC)),
            icon: const Icon(Ionicons.flashOutline, size: 16),
            label: const Text('Use test card'),
          ),
        ),
        _Field(
          controller: _number,
          label: 'Card number',
          hint: '1234 5678 9012 3456',
          icon: Ionicons.cardOutline,
          keyboard: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16), _GroupFormatter(4, ' ')],
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _Field(
              controller: _expiry,
              label: 'Expiry',
              hint: 'MM/YY',
              icon: Ionicons.calendarOutline,
              keyboard: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4), _GroupFormatter(2, '/', once: true)],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Field(
              controller: _cvv,
              focus: _cvvFocus,
              label: 'CVV',
              hint: '123',
              icon: Ionicons.keyOutline,
              keyboard: TextInputType.number,
              obscure: true,
              formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _Field(
          controller: _name,
          label: 'Name on card',
          hint: 'As it appears on the card',
          icon: Ionicons.personOutline,
          caps: TextCapitalization.words,
        ),
      ]);

  Widget _walletInfo() {
    final apple = _method == _Method.applePay;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(children: [
        Icon(apple ? Ionicons.logoApple : Ionicons.logoGoogle, color: Colors.white, size: 44),
        const SizedBox(height: 12),
        Text(apple ? 'Apple Pay' : 'Google Pay', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          'Pay ${formatCurrency(_total)} with the card in your ${apple ? 'Wallet' : 'Google account'}. In demo mode it is confirmed straight away.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white60, height: 1.35),
        ),
      ]),
    );
  }

  // ── Processing / success / receipt ──

  Widget _processing() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 120,
            height: 120,
            child: AnimatedBuilder(
              animation: _spin,
              builder: (_, _) => CustomPaint(painter: _RingPainter(_spin.value)),
            ),
          ),
          const SizedBox(height: 28),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(_step, key: ValueKey(_step), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 6),
          Text(formatCurrency(_total), style: const TextStyle(color: Colors.white54, fontSize: 14)),
        ]),
      );

  Widget _success() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: _tick,
            builder: (_, _) {
              final t = Curves.elasticOut.transform(_tick.value.clamp(0, 1));
              return Transform.scale(
                scale: 0.4 + 0.6 * t,
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(colors: [Color(0xFF34D399), Color(0xFF059669)]),
                    boxShadow: [BoxShadow(color: const Color(0xFF10B981).withValues(alpha: 0.5 * _tick.value), blurRadius: 40, spreadRadius: 6)],
                  ),
                  child: CustomPaint(painter: _TickPainter(Curves.easeOut.transform(_tick.value))),
                ),
              );
            },
          ),
          const SizedBox(height: 26),
          const Text('Payment successful', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('${formatCurrency(_total)} to ${widget.sellerName}', style: const TextStyle(color: Colors.white60)),
        ]),
      );

  Widget _receipt() {
    final order = _order!;
    return Column(children: [
      const SizedBox(height: 18),
      const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Ionicons.checkmarkCircle, color: Color(0xFF34D399), size: 22),
        SizedBox(width: 8),
        Text('Order placed', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 4),
      Text('${order.sellerName} has your order. Follow it in your chat.', textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white60, fontSize: 13.5)),
      const SizedBox(height: 14),
      // The printer slot the receipt comes out of.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Container(
          height: 12,
          decoration: BoxDecoration(
            color: const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3))],
          ),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
          child: AnimatedBuilder(
            animation: _print,
            builder: (_, child) => ClipRect(
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: Curves.easeOutCubic.transform(_print.value),
                child: child,
              ),
            ),
            child: Transform.translate(offset: const Offset(0, -6), child: OrderReceipt(order: order)),
          ),
        ),
      ),
      // No button: the chat opens by itself a moment after the receipt.
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _print, curve: const Interval(0.6, 1)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            // The seconds left, in a ring that empties.
            SizedBox(
              width: 34,
              height: 34,
              child: Stack(alignment: Alignment.center, children: [
                TweenAnimationBuilder<double>(
                  key: ValueKey(_back),
                  tween: Tween(begin: (_back ?? 3) / 3, end: ((_back ?? 3) - 1) / 3),
                  duration: const Duration(seconds: 1),
                  builder: (_, v, _) => CircularProgressIndicator(
                    value: v,
                    strokeWidth: 3,
                    color: const Color(0xFF34D399),
                    backgroundColor: Colors.white12,
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text('${_back ?? 3}', key: ValueKey(_back),
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text('Back to your chat with ${widget.sellerName} in ${_back ?? 3}s',
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    ]);
  }
}

// ── Pieces ──

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)]),
          ),
        ),
      );
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.method, required this.selected, required this.onTap});
  final _Method method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (method) {
      _Method.card => (Ionicons.card, 'Card'),
      _Method.applePay => (Ionicons.logoApple, 'Apple Pay'),
      _Method.googlePay => (Ionicons.logoGoogle, 'Google Pay'),
    };
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 58,
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? Colors.white : Colors.white12),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 20, color: selected ? const Color(0xFF0B1020) : Colors.white70),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: selected ? const Color(0xFF0B1020) : Colors.white70, fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({required this.number, required this.name, required this.expiry});
  final String number;
  final String name;
  final String expiry;

  String get _brand => number.startsWith('4')
      ? 'VISA'
      : number.startsWith(RegExp('5[1-5]|2[2-7]'))
          ? 'mastercard'
          : number.startsWith(RegExp('3[47]'))
              ? 'AMEX'
              : '';

  @override
  Widget build(BuildContext context) {
    final shown = (number.padRight(16, '•')).replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ').trim();
    return AspectRatio(
      aspectRatio: 1.586,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF4F46E5), Color(0xFF7C3AED), Color(0xFF0EA5E9)],
          ),
          boxShadow: [BoxShadow(color: const Color(0xFF6366F1).withValues(alpha: 0.45), blurRadius: 30, offset: const Offset(0, 14))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40,
              height: 30,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: const LinearGradient(colors: [Color(0xFFFDE68A), Color(0xFFF59E0B)]),
              ),
            ),
            const SizedBox(width: 10),
            const Icon(Icons.contactless_outlined, color: Colors.white70, size: 24),
            const Spacer(),
            Text(_brand, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic)),
          ]),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(shown,
                style: const TextStyle(color: Colors.white, fontSize: 22, letterSpacing: 2, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('CARDHOLDER', style: TextStyle(color: Colors.white60, fontSize: 9.5, letterSpacing: 1.2)),
                const SizedBox(height: 2),
                Text(name.isEmpty ? 'YOUR NAME' : name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('EXPIRES', style: TextStyle(color: Colors.white60, fontSize: 9.5, letterSpacing: 1.2)),
              const SizedBox(height: 2),
              Text(expiry.isEmpty ? 'MM/YY' : expiry, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
            ]),
          ]),
        ]),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.cvv});
  final String cvv;
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1.586,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(colors: [Color(0xFF312E81), Color(0xFF4C1D95)]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 26),
            Container(height: 42, color: Colors.black87),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                Expanded(child: Container(height: 36, color: Colors.white70)),
                Container(
                  width: 64,
                  height: 36,
                  color: Colors.white,
                  alignment: Alignment.center,
                  child: Text(cvv.isEmpty ? 'CVV' : '•' * cvv.length,
                      style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w700, letterSpacing: 2)),
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.keyboard,
    this.formatters,
    this.focus,
    this.obscure = false,
    this.caps = TextCapitalization.none,
  });
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final FocusNode? focus;
  final bool obscure;
  final TextCapitalization caps;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        focusNode: focus,
        keyboardType: keyboard,
        inputFormatters: formatters,
        obscureText: obscure,
        textCapitalization: caps,
        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        cursorColor: const Color(0xFFA5B4FC),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle: const TextStyle(color: Colors.white54),
          hintStyle: const TextStyle(color: Colors.white24),
          prefixIcon: Icon(icon, color: Colors.white54, size: 20),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.06),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Colors.white12)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFA5B4FC), width: 1.6)),
        ),
      );
}

class _PayButton extends StatelessWidget {
  const _PayButton({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  static const green = false;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 58,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: green ? const [Color(0xFF10B981), Color(0xFF059669)] : const [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            ),
            boxShadow: [
              BoxShadow(color: (green ? const Color(0xFF10B981) : const Color(0xFF6366F1)).withValues(alpha: 0.45), blurRadius: 22, offset: const Offset(0, 10)),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: Colors.white, size: 19),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Inserts [sep] every [every] digits ("4242 4242", "12/27").
class _GroupFormatter extends TextInputFormatter {
  _GroupFormatter(this.every, this.sep, {this.once = false});
  final int every;
  final String sep;
  final bool once;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % every == 0 && (!once || i == every)) b.write(sep);
      b.write(digits[i]);
    }
    final text = b.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = Colors.white10;
    canvas.drawCircle(rect.center, size.width / 2 - 4, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: const [Color(0x006366F1), Color(0xFF6366F1), Color(0xFF34D399)],
        transform: GradientRotation(t * 2 * math.pi),
      ).createShader(rect);
    canvas.drawArc(rect.deflate(4), t * 2 * math.pi, math.pi * 1.3, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.t != t;
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.67)
      ..lineTo(size.width * 0.73, size.height * 0.36);
    final metric = p.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t;
}
