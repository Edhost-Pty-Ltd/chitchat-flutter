import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timeline_tile/timeline_tile.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/firebase/firebase_providers.dart' show currentUidProvider;
import '../../../core/routing/routes.dart';
import '../data/order_service.dart';
import '../domain/cart.dart';
import 'payment_sheet.dart';
import '../../../core/widgets/app_sheet.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Public entry point — drop into the ChatScreen body Column.
// ─────────────────────────────────────────────────────────────────────────────

/// Real-time order banner below the pinned message bar.
///
/// • **Buyer** sees the status and a "Pay now" button (while `pending`).
/// • **Seller** sees the status and a pencil to open the status editor.
///
/// Returns [SizedBox.shrink()] when the chat has no active order.
class ChatOrderBanner extends ConsumerWidget {
  const ChatOrderBanner({super.key, required this.chatId});
  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(chatActiveOrderProvider(chatId));
    return orderAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (order) => order == null
          ? const SizedBox.shrink()
          : _OrderBannerContent(order: order),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Banner content
// ─────────────────────────────────────────────────────────────────────────────

class _OrderBannerContent extends ConsumerWidget {
  const _OrderBannerContent({required this.order});
  final AppOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final me = ref.watch(currentUidProvider) ?? '';
    final isSeller = order.sellerId == me;
    final (statusColor, statusIcon) = _statusVisuals(order.status);

    return Material(
      color: dark
          ? scheme.surface.withValues(alpha: 0.97)
          : const Color(0xFFF0F9FF).withValues(alpha: 0.98),
      child: InkWell(
        onTap: () => isSeller
            ? _openStatusEditor(context, order)
            : _openOrderDetail(context, order),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
              child: Row(
                children: [
                  _PulseDot(color: statusColor),
                  const SizedBox(width: 8),
                  Icon(statusIcon, size: 16, color: statusColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Order #${_shortId(order.orderId)}  ·  ${order.status.label}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    formatCurrency(order.total),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (isSeller)
                    _ActionBox(
                      icon: Ionicons.createOutline,
                      onTap: () => _openStatusEditor(context, order),
                    )
                  else if (order.status == OrderStatus.pending)
                    FilledButton.icon(
                      onPressed: () => PaymentSheet.show(context, order),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      icon: const Icon(Ionicons.cardOutline, size: 14),
                      label: const Text('Pay now'),
                    )
                  else
                    _ActionBox(
                      icon: Ionicons.chevronForward,
                      onTap: () => _openOrderDetail(context, order),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOut,
                  tween: Tween(begin: 0, end: order.status.progress),
                  builder: (ctx, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 4,
                    backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
                    valueColor: AlwaysStoppedAnimation(statusColor),
                  ),
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.onSurface.withValues(alpha: 0.07),
            ),
          ],
        ),
      ),
    );
  }

  void _openOrderDetail(BuildContext context, AppOrder order) {
    context.push(Routes.orderTracking(order.orderId), extra: order);
  }

  void _openStatusEditor(BuildContext context, AppOrder order) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StatusEditorSheet(order: order),
    );
  }
}

class _ActionBox extends StatelessWidget {
  const _ActionBox({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 17, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status colours
// ─────────────────────────────────────────────────────────────────────────────

(Color, IconData) _statusVisuals(OrderStatus status) => switch (status) {
  OrderStatus.pending => (const Color(0xFFD97706), Ionicons.timeOutline),
  OrderStatus.confirmed => (
    const Color(0xFF0891B2),
    Ionicons.checkmarkCircleOutline,
  ),
  OrderStatus.processing => (const Color(0xFF8B5CF6), Ionicons.syncOutline),
  OrderStatus.shipped => (const Color(0xFF3B82F6), Ionicons.paperPlaneOutline),
  OrderStatus.outForDelivery => (
    const Color(0xFF10B981),
    Ionicons.bicycleOutline,
  ),
  OrderStatus.delivered => (AppColors.success, Ionicons.bagCheckOutline),
  OrderStatus.cancelled => (AppColors.danger, Ionicons.closeCircleOutline),
};

String _shortId(String id) => id.length > 6 ? id.substring(id.length - 6) : id;

// ─────────────────────────────────────────────────────────────────────────────
// Animated pulse dot
// ─────────────────────────────────────────────────────────────────────────────

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _anim = Tween<double>(
      begin: 0.4,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, _) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: _anim.value),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Order detail sheet (buyer: timeline)
// ─────────────────────────────────────────────────────────────────────────────

// ignore: unused_element
class _OrderDetailSheet extends StatelessWidget {
  const _OrderDetailSheet({required this.order});
  final AppOrder order;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final allStatuses = OrderStatus.values
        .where((s) => s != OrderStatus.cancelled)
        .toList();
    final curIdx = allStatuses.indexOf(order.status);

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, ctrl) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Scaffold(
          backgroundColor: scheme.surface,
          body: Column(
            children: [
              _Handle(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(
                      'Order #${_shortId(order.orderId)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    _StatusChip(status: order.status),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Icon(
                      Ionicons.storefrontOutline,
                      size: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(order.sellerName, style: theme.textTheme.bodySmall),
                    const Spacer(),
                    Text(
                      formatCurrency(order.total),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  controller: ctrl,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    Text(
                      'Status timeline',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...List.generate(allStatuses.length, (i) {
                      final s = allStatuses[i];
                      final done = i <= curIdx;
                      final active = i == curIdx;
                      final (color, icon) = _statusVisuals(s);
                      return TimelineTile(
                        isFirst: i == 0,
                        isLast: i == allStatuses.length - 1,
                        indicatorStyle: IndicatorStyle(
                          width: 36,
                          height: 36,
                          indicator: Container(
                            decoration: BoxDecoration(
                              color: done
                                  ? color.withValues(alpha: 0.15)
                                  : scheme.surfaceContainerHighest,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: done
                                    ? color
                                    : scheme.outline.withValues(alpha: 0.3),
                                width: active ? 2.5 : 1.5,
                              ),
                            ),
                            child: Icon(
                              done ? Ionicons.checkmarkSharp : icon,
                              size: 18,
                              color: done
                                  ? color
                                  : scheme.onSurface.withValues(alpha: 0.3),
                            ),
                          ),
                        ),
                        beforeLineStyle: LineStyle(
                          color: done
                              ? color.withValues(alpha: 0.5)
                              : scheme.outline.withValues(alpha: 0.2),
                          thickness: 2,
                        ),
                        endChild: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.label,
                                style: TextStyle(
                                  fontWeight: active
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: done
                                      ? scheme.onSurface
                                      : scheme.onSurface.withValues(
                                          alpha: 0.35,
                                        ),
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                s.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: done
                                      ? scheme.onSurfaceVariant
                                      : scheme.onSurface.withValues(
                                          alpha: 0.25,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 20),
                    Text(
                      'Items',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...order.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              '×${item.quantity}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              formatCurrency(item.price * item.quantity),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    _SummaryRow('Subtotal', formatCurrency(order.subtotal)),
                    _SummaryRow('Tax (15%)', formatCurrency(order.tax)),
                    _SummaryRow(
                      'Delivery',
                      order.deliveryFee == 0
                          ? 'FREE 🎉'
                          : formatCurrency(order.deliveryFee),
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          formatCurrency(order.total),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status editor sheet  —  SELLER ONLY
// ─────────────────────────────────────────────────────────────────────────────

class _StatusEditorSheet extends ConsumerStatefulWidget {
  const _StatusEditorSheet({required this.order});
  final AppOrder order;

  @override
  ConsumerState<_StatusEditorSheet> createState() => _StatusEditorSheetState();
}

class _StatusEditorSheetState extends ConsumerState<_StatusEditorSheet> {
  late OrderStatus _selected;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.order.status;
  }

  Future<void> _save() async {
    if (_selected == widget.order.status) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(orderServiceProvider)
          .updateStatus(widget.order.orderId, _selected);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not update: $e')));
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final statuses = OrderStatus.values
        .where((s) => s != OrderStatus.cancelled)
        .toList();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Container(
          color: scheme.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Handle(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(
                      'Update order status',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '#${_shortId(widget.order.orderId)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ...statuses.map((s) {
                final (color, icon) = _statusVisuals(s);
                final isSelected = s == _selected;
                final isCurrent = s == widget.order.status;
                return InkWell(
                  onTap: () => setState(() => _selected = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? color.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? color.withValues(alpha: 0.5)
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 22, color: color),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    s.label,
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: scheme.onSurface,
                                      fontSize: 15,
                                    ),
                                  ),
                                  if (isCurrent) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        'Current',
                                        style: TextStyle(
                                          color: color,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                s.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Ionicons.checkmarkCircle,
                            color: color,
                            size: 22,
                          ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Save status',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status chip
// ─────────────────────────────────────────────────────────────────────────────

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = _statusVisuals(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared handle widget
// ─────────────────────────────────────────────────────────────────────────────

class _Handle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(top: 12, bottom: 16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
