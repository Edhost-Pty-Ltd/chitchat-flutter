import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../../chats/screens/location_view_screen.dart';
import '../../media/widgets/storage_image.dart';
import '../data/shop_orders.dart';
import '../domain/shop_order.dart';
import 'order_receipt.dart';

const _green = Color(0xFF16A34A);
const _greenSoft = Color(0xFF22C55E);

// ─── Status bar under the chat header ───────────────────────────────────────

/// The chat's open order, under the header: its status with the icon on a
/// green disc for the customer, a step bar, and (for the business) an
/// Update button. Tap for the details and receipt.
class OrderStatusBar extends ConsumerWidget {
  const OrderStatusBar({super.key, required this.chatId});
  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(activeShopOrderProvider(chatId)).value;
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: order == null ? const SizedBox(width: double.infinity) : _Bar(order: order),
    );
  }
}

class _Bar extends ConsumerWidget {
  const _Bar({required this.order});
  final ShopOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final me = ref.watch(currentUidProvider);
    final seller = order.sellerId == me;
    final (color, icon) = orderStatusVisuals(order.status);
    // The customer always sees the status on green; the business sees its colour.
    final disc = seller ? color : _green;
    final step = orderSteps.indexOf(order.status);

    return Material(
      color: dark ? const Color(0xFF111827) : Colors.white,
      child: InkWell(
        onTap: () => showOrderDetails(context, order),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5), width: 0.6)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              _StatusDisc(color: disc, icon: icon, pulse: order.isActive),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(order.status.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: seller ? null : _green)),
                    ),
                    const SizedBox(width: 6),
                    Text('· ${order.number}', style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 1),
                  Text(
                    '${orderStatusLine(order.status, seller: seller)} · ${formatCurrency(order.total)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ]),
              ),
              if (seller && order.isActive)
                FilledButton.tonal(
                  onPressed: () => showOrderStatusEditor(context, order),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Update', style: TextStyle(fontWeight: FontWeight.w700)),
                )
              else
                Icon(Ionicons.chevronForward, size: 18, color: theme.colorScheme.onSurfaceVariant),
            ]),
            if (step >= 0) ...[
              const SizedBox(height: 9),
              _StepBar(step: step, color: seller ? color : _greenSoft),
            ],
          ]),
        ),
      ),
    );
  }
}

class _StatusDisc extends StatefulWidget {
  const _StatusDisc({required this.color, required this.icon, required this.pulse});
  final Color color;
  final IconData icon;
  final bool pulse;
  @override
  State<_StatusDisc> createState() => _StatusDiscState();
}

class _StatusDiscState extends State<_StatusDisc> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _StatusDisc old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_c.isAnimating) _c.repeat();
    if (!widget.pulse) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 40,
        height: 40,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) => Stack(alignment: Alignment.center, children: [
            if (widget.pulse)
              Container(
                width: 30 + 14 * _c.value,
                height: 30 + 14 * _c.value,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.28 * (1 - _c.value))),
              ),
            child!,
          ]),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color.lerp(widget.color, Colors.white, 0.15)!, widget.color]),
              boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 3))],
            ),
            child: Icon(widget.icon, color: Colors.white, size: 18),
          ),
        ),
      );
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.color});
  final int step;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final off = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5);
    return Row(children: [
      for (var i = 0; i < orderSteps.length; i++) ...[
        if (i > 0) const SizedBox(width: 4),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            height: 4,
            decoration: BoxDecoration(color: i <= step ? color : off, borderRadius: BorderRadius.circular(2)),
          ),
        ),
      ],
    ]);
  }
}

// ─── Order details (timeline + receipt) ─────────────────────────────────────

Future<void> showOrderDetails(BuildContext context, ShopOrder order) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DetailsSheet(chatId: order.chatId, orderId: order.id, initial: order),
    );

class _DetailsSheet extends ConsumerWidget {
  const _DetailsSheet({required this.chatId, required this.orderId, required this.initial});
  final String chatId;
  final String orderId;
  final ShopOrder initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(shopOrderProvider((chatId: chatId, orderId: orderId))).value ?? initial;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final me = ref.watch(currentUidProvider);
    final seller = order.sellerId == me;
    final mq = MediaQuery.of(context);

    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.9),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : const Color(0xFFF4F6FA),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 10),
        Container(width: 40, height: 4, decoration: BoxDecoration(color: theme.colorScheme.outlineVariant, borderRadius: BorderRadius.circular(2))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Order ${order.number}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text(seller ? 'From ${order.customerName}' : 'With ${order.sellerName}',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              ]),
            ),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Ionicons.close)),
          ]),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + mq.padding.bottom),
            children: [
              _Timeline(order: order, seller: seller),
              if (order.deliveryAddress != null || order.deliveryNotes != null) ...[
                const SizedBox(height: 14),
                _InfoCard(children: [
                  if (order.deliveryAddress != null)
                    _InfoRow(icon: Ionicons.locationOutline, title: 'Delivery', text: order.deliveryAddress!),
                  if (order.deliveryLat != null && order.deliveryLng != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => LocationViewScreen(
                            lat: order.deliveryLat!,
                            lng: order.deliveryLng!,
                            name: 'Delivery for ${order.customerName}',
                            address: order.deliveryAddress,
                          ),
                        )),
                        icon: const Icon(Ionicons.mapOutline, size: 17),
                        label: const Text('Show on map and get directions'),
                      ),
                    ),
                  if (order.deliveryNotes != null)
                    _InfoRow(icon: Ionicons.documentTextOutline, title: 'Note', text: order.deliveryNotes!),
                ]),
              ],
              const SizedBox(height: 18),
              OrderReceipt(order: order),
              const SizedBox(height: 18),
              if (seller && order.isActive)
                FilledButton.icon(
                  onPressed: () => showOrderStatusEditor(context, order),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  icon: const Icon(Ionicons.swapVertical),
                  label: const Text('Update status', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ),
              if (!seller && order.status == OrderStatus.pending)
                TextButton(
                  onPressed: () async {
                    final ok = await confirm(
                      context,
                      title: 'Cancel this order?',
                      message: '${order.sellerName} has not confirmed it yet.',
                      confirmLabel: 'Cancel order',
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    await runWithProgress(context, () => ref.read(shopOrdersProvider).setStatus(order, OrderStatus.cancelled));
                  },
                  style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  child: const Text('Cancel order'),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.order, required this.seller});
  final ShopOrder order;
  final bool seller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final cancelled = order.status == OrderStatus.cancelled;
    final steps = cancelled ? [OrderStatus.pending, OrderStatus.cancelled] : orderSteps;
    final current = steps.indexOf(order.status);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      decoration: BoxDecoration(color: dark ? const Color(0xFF151B26) : Colors.white, borderRadius: BorderRadius.circular(22)),
      child: Column(children: [
        for (var i = 0; i < steps.length; i++)
          _TimelineRow(
            status: steps[i],
            done: i <= current,
            current: i == current,
            last: i == steps.length - 1,
            at: order.statusAt[steps[i].name],
            seller: seller,
          ),
      ]),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.status, required this.done, required this.current, required this.last, required this.seller, this.at});
  final OrderStatus status;
  final bool done;
  final bool current;
  final bool last;
  final bool seller;
  final DateTime? at;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (color, icon) = orderStatusVisuals(status);
    final on = status == OrderStatus.cancelled ? color : _green;
    final off = theme.colorScheme.outlineVariant;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 34,
          child: Column(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: current ? 34 : 26,
              height: current ? 34 : 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? on : Colors.transparent,
                border: Border.all(color: done ? on : off, width: 2),
                boxShadow: current ? [BoxShadow(color: on.withValues(alpha: 0.4), blurRadius: 10)] : null,
              ),
              child: Icon(done ? icon : icon, size: current ? 17 : 13, color: done ? Colors.white : off),
            ),
            if (!last)
              Expanded(
                child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: done ? on.withValues(alpha: 0.6) : off.withValues(alpha: 0.6)),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: current ? 6 : 3, bottom: last ? 10 : 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(status.label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                    color: done ? (current ? on : null) : theme.colorScheme.onSurfaceVariant,
                  )),
              if (current || at != null)
                Text(
                  [if (current) orderStatusLine(status, seller: seller), if (at != null) DateFormat('d MMM, HH:mm').format(at!)].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: dark ? const Color(0xFF151B26) : Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(children: children),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            Text(text, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
          ]),
        ),
      ]),
    );
  }
}

// ─── Status editor (business) ───────────────────────────────────────────────

Future<void> showOrderStatusEditor(BuildContext context, ShopOrder order) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StatusEditor(order: order),
    );

class _StatusEditor extends ConsumerStatefulWidget {
  const _StatusEditor({required this.order});
  final ShopOrder order;
  @override
  ConsumerState<_StatusEditor> createState() => _StatusEditorState();
}

class _StatusEditorState extends ConsumerState<_StatusEditor> {
  late OrderStatus _selected = _next(widget.order.status);
  bool _saving = false;

  static OrderStatus _next(OrderStatus s) {
    final i = orderSteps.indexOf(s);
    return i >= 0 && i < orderSteps.length - 1 ? orderSteps[i + 1] : s;
  }

  Future<void> _save() async {
    if (_selected == widget.order.status) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(shopOrdersProvider).setStatus(widget.order, _selected);
      HapticFeedback.mediumImpact();
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'Order ${widget.order.number}: ${_selected.label}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final options = [...orderSteps, OrderStatus.cancelled];
    final now = widget.order.status;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: theme.colorScheme.outlineVariant, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            Text('Update order ${widget.order.number}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            Text('${widget.order.customerName} sees the new status straight away.', style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            for (final s in options)
              Builder(builder: (_) {
                final (color, icon) = orderStatusVisuals(s);
                final selected = s == _selected;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Material(
                    color: selected ? color.withValues(alpha: dark ? 0.22 : 0.1) : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() => _selected = s),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                            child: Icon(icon, color: Colors.white, size: 17),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s.label, style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600, fontSize: 15)),
                              Text(s == now ? 'Current status' : orderStatusLine(s, seller: false),
                                  style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
                            ]),
                          ),
                          AnimatedOpacity(
                            duration: const Duration(milliseconds: 150),
                            opacity: selected ? 1 : 0,
                            child: Icon(Ionicons.checkmarkCircle, color: color),
                          ),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: _saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(_selected == now ? 'Done' : 'Set to ${_selected.label}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ─── Order card in the chat ─────────────────────────────────────────────────

/// The order message: items, total, paid badge and the live status.
class OrderMessageCard extends ConsumerWidget {
  const OrderMessageCard({super.key, required this.chatId, required this.snapshot});
  final String chatId;

  /// The message's copy (`order` on the message).
  final Map<String, dynamic> snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderId = snapshot['orderId'] as String;
    final live = ref.watch(shopOrderProvider((chatId: chatId, orderId: orderId))).value;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final items = [
      for (final e in (snapshot['items'] as List? ?? const []))
        if (e is Map) ShopOrderItem.fromMap(e),
    ];
    final total = live?.total ?? (snapshot['total'] as num?)?.toDouble() ?? 0;
    final number = live?.number ?? (snapshot['number'] as String? ?? '');
    final status = live?.status ?? OrderStatus.pending;
    final (color, icon) = orderStatusVisuals(status);
    final me = ref.watch(currentUidProvider);
    final seller = (live?.sellerId ?? snapshot['sellerId']) == me;
    final disc = seller || status == OrderStatus.cancelled ? color : _green;
    final count = items.fold<int>(0, (s, i) => s + i.qty);

    return GestureDetector(
      onTap: live == null ? null : () => showOrderDetails(context, live),
      child: Container(
        width: 264,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF111827) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.3 : 0.08), blurRadius: 14, offset: const Offset(0, 5))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF10B981), Color(0xFF047857)]),
            ),
            child: Row(children: [
              const Icon(Ionicons.bagCheck, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Order placed', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(number, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(20)),
                child: const Text('PAID', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
              ),
            ]),
          ),
          // Items
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(children: [
              SizedBox(
                width: 56,
                height: 44,
                child: Stack(children: [
                  for (var i = items.length.clamp(0, 3) - 1; i >= 0; i--)
                    Positioned(
                      left: i * 9.0,
                      child: Container(
                        width: 38,
                        height: 44,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: dark ? const Color(0xFF111827) : Colors.white, width: 2),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: items[i].imagePath != null
                              ? StorageImage(items[i].imagePath!, fit: BoxFit.cover)
                              : ColoredBox(
                                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                                  child: Icon(Ionicons.cubeOutline, size: 16, color: theme.colorScheme.primary),
                                ),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    items.isEmpty ? 'Order' : items.first.name + (items.length > 1 ? ' +${items.length - 1} more' : ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  Text('$count item${count == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
                ]),
              ),
              Text(formatCurrency(total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
          ),
          // Live status
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 7, 12, 7),
              decoration: BoxDecoration(color: disc.withValues(alpha: dark ? 0.18 : 0.08), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: disc, shape: BoxShape.circle),
                  child: Icon(icon, size: 14, color: Colors.white),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(status.label, style: TextStyle(fontWeight: FontWeight.w800, color: disc, fontSize: 13.5)),
                ),
                Text('View receipt', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
