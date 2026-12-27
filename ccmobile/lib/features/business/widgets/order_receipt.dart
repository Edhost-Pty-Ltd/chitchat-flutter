import 'package:intl/intl.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/formatters.dart';
import '../../media/widgets/storage_image.dart';
import '../domain/shop_order.dart';

/// A paper receipt for an order: torn edges, the business, every line, the
/// totals with VAT and how it was paid.
class OrderReceipt extends StatelessWidget {
  const OrderReceipt({super.key, required this.order});
  final ShopOrder order;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF111827);
    const faint = Color(0xFF6B7280);
    const paper = Color(0xFFFFFFFF);
    final when = order.createdAt ?? DateTime.now();
    final pay = order.payment;

    Widget row(String l, String r, {bool bold = false, Color color = ink, double size = 14}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
              child: Text(l, style: TextStyle(color: bold ? ink : faint, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
            ),
            Text(r, style: TextStyle(color: color, fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );

    return PhysicalShape(
      clipper: const _TornEdges(),
      color: paper,
      elevation: 10,
      shadowColor: Colors.black38,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 30, 22, 30),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: ink),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Business
            Center(
              child: Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(color: Color(0xFFECFDF5), shape: BoxShape.circle),
                child: const Icon(Ionicons.storefront, color: Color(0xFF059669), size: 22),
              ),
            ),
            const SizedBox(height: 10),
            Text(order.sellerName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            const SizedBox(height: 2),
            Text('Order ${order.number}', textAlign: TextAlign.center, style: const TextStyle(color: faint, fontSize: 13, fontWeight: FontWeight.w600)),
            Text(DateFormat('d MMM y · HH:mm').format(when), textAlign: TextAlign.center, style: const TextStyle(color: faint, fontSize: 12.5)),
            const _Dashes(),

            // Lines
            for (final i in order.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: i.imagePath != null
                          ? StorageImage(i.imagePath!, fit: BoxFit.cover)
                          : const ColoredBox(color: Color(0xFFF3F4F6), child: Icon(Ionicons.cubeOutline, size: 18, color: faint)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      Text('${i.qty} × ${i.unitPrice > 0 ? formatCurrency(i.unitPrice) : i.priceText}', style: const TextStyle(color: faint, fontSize: 12.5)),
                    ]),
                  ),
                  Text(formatCurrency(i.lineTotal), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                ]),
              ),
            const _Dashes(),
            row('Subtotal', formatCurrency(order.subtotal)),
            row('Delivery', order.deliveryFee == 0 ? 'Free' : formatCurrency(order.deliveryFee)),
            row('VAT included (15%)', formatCurrency(order.vatIncluded)),
            const SizedBox(height: 6),
            row('Total paid', formatCurrency(order.total), bold: true, size: 17, color: const Color(0xFF059669)),
            const _Dashes(),
            if (pay != null) ...[
              Row(children: [
                Icon(pay.icon, size: 16, color: ink),
                const SizedBox(width: 6),
                Text(pay.label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(20)),
                  child: const Text('PAID', style: TextStyle(color: Color(0xFF059669), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                ),
              ]),
              const SizedBox(height: 6),
              row('Reference', pay.reference, size: 12.5),
              if (pay.demo)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Demo payment: no money was charged.', textAlign: TextAlign.center, style: TextStyle(color: faint, fontSize: 11.5, fontStyle: FontStyle.italic)),
                ),
            ],
            const SizedBox(height: 10),
            const Text('Thank you for your order', textAlign: TextAlign.center, style: TextStyle(color: faint, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class _Dashes extends StatelessWidget {
  const _Dashes();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (_, box) {
            final n = (box.maxWidth / 9).floor();
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (var i = 0; i < n; i++) Container(width: 5, height: 1.4, color: const Color(0xFFD1D5DB))],
            );
          },
        ),
      );
}

/// Zig-zag top and bottom, like a till slip.
class _TornEdges extends CustomClipper<Path> {
  const _TornEdges();
  @override
  Path getClip(Size size) {
    const tooth = 9.0;
    const depth = 6.0;
    final p = Path()..moveTo(0, depth);
    var x = 0.0;
    var up = true;
    while (x < size.width) {
      x = (x + tooth).clamp(0, size.width);
      p.lineTo(x, up ? 0 : depth);
      up = !up;
    }
    p.lineTo(size.width, size.height - depth);
    x = size.width;
    up = true;
    while (x > 0) {
      x = (x - tooth).clamp(0, size.width);
      p.lineTo(x, up ? size.height : size.height - depth);
      up = !up;
    }
    p.close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
