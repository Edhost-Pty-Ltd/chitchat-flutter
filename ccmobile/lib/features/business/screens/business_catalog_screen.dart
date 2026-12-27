import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';


import '../../../core/widgets/state_views.dart';
import '../../media/widgets/storage_image.dart';
import '../../profile/domain/user_profile.dart';
import '../../profile/providers/display_name.dart';
import '../../../core/utils/formatters.dart';
import '../data/business_repository.dart';
import '../domain/shop_order.dart';
import 'shop_checkout_screen.dart';
import '../../../core/widgets/app_sheet.dart';

// ─── Cart state ──────────────────────────────────────────────────────────────

class CartEntry {
  const CartEntry({required this.item, required this.qty});
  final CatalogItem item;
  final int qty;
  CartEntry copyWith({int? qty}) => CartEntry(item: item, qty: qty ?? this.qty);
}

class CartNotifier extends Notifier<List<CartEntry>> {
  @override
  List<CartEntry> build() => const [];

  void add(CatalogItem item) {
    final idx = state.indexWhere((e) => e.item.id == item.id);
    if (idx < 0) {
      state = [...state, CartEntry(item: item, qty: 1)];
    } else {
      state = [
        for (var i = 0; i < state.length; i++)
          i == idx ? state[i].copyWith(qty: state[i].qty + 1) : state[i],
      ];
    }
  }

  void remove(String itemId) {
    final idx = state.indexWhere((e) => e.item.id == itemId);
    if (idx < 0) return;
    final newQty = state[idx].qty - 1;
    if (newQty <= 0) {
      state = state.where((e) => e.item.id != itemId).toList();
    } else {
      state = [
        for (var i = 0; i < state.length; i++)
          i == idx ? state[i].copyWith(qty: newQty) : state[i],
      ];
    }
  }

  void clear() => state = const [];
}

final _cartProvider =
    NotifierProvider.autoDispose<CartNotifier, List<CartEntry>>(
      CartNotifier.new,
    );

// ─── Main screen ─────────────────────────────────────────────────────────────

class BusinessCatalogScreen extends ConsumerStatefulWidget {
  const BusinessCatalogScreen({
    super.key,
    required this.ownerUid,
    this.ownerProfile,
    this.chatId,
  });
  final String ownerUid;
  final UserProfile? ownerProfile;

  /// The chat with this business, when opened from it (orders go there).
  final String? chatId;

  @override
  ConsumerState<BusinessCatalogScreen> createState() =>
      _BusinessCatalogScreenState();
}

class _BusinessCatalogScreenState extends ConsumerState<BusinessCatalogScreen> {
  String? _collectionId;

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(catalogProvider(widget.ownerUid));
    final collections =
        ref.watch(catalogCollectionsProvider(widget.ownerUid)).value ??
        const [];
    final ownerName = ref.watch(displayNameProvider(widget.ownerUid));
    final cartTotal = ref.watch(
      _cartProvider.select((c) => c.fold(0, (s, e) => s + e.qty)),
    );

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: dark ? Colors.black : const Color(0xFFF2F2F7),
      body: AsyncValueView(
        value: items,
        onRetry: () => ref.invalidate(catalogProvider(widget.ownerUid)),
        isEmpty: (l) => l.where((i) => i.available).isEmpty,
        empty: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Ionicons.chevronBack),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Text('Catalog'),
            centerTitle: true,
          ),
          body: const EmptyState(
            icon: Ionicons.storefrontOutline,
            title: 'No items yet',
          ),
        ),
        data: (all) {
          final visible = all
              .where(
                (i) =>
                    i.available &&
                    (_collectionId == null || i.collectionId == _collectionId),
              )
              .toList();
          return Stack(
            children: [
              CustomScrollView(
                slivers: [
                  // ── App bar ──
                  SliverAppBar(
                    pinned: true,
                    backgroundColor: dark
                        ? const Color(0xFF1C1C1E)
                        : Colors.white,
                    leading: IconButton(
                      icon: const Icon(Ionicons.chevronBack),
                      onPressed: () => Navigator.pop(context),
                    ),
                    title: Text(ownerName.isEmpty ? 'Catalog' : 'Catalog'),
                    centerTitle: true,
                    actions: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          IconButton(
                            icon: const Icon(Ionicons.cartOutline),
                            onPressed: cartTotal > 0
                                ? () => _openCart(context, ownerName)
                                : null,
                            color: cartTotal > 0
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          if (cartTotal > 0)
                            Positioned(
                              right: 6,
                              top: 6,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '$cartTotal',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Ionicons.ellipsisHorizontal),
                        onPressed: () {},
                      ),
                    ],
                  ),

                  // ── Business header (cover + name + about) ──
                  SliverToBoxAdapter(
                    child: _CatalogHeader(
                      profile: widget.ownerProfile,
                      ownerUid: widget.ownerUid,
                    ),
                  ),

                  // ── Collection filter chips ──
                  if (collections.isNotEmpty)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 52,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: const Text('All'),
                                selected: _collectionId == null,
                                onSelected: (_) =>
                                    setState(() => _collectionId = null),
                              ),
                            ),
                            for (final c in collections)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('${c.emoji ?? '📦'} ${c.name}'),
                                  selected: _collectionId == c.id,
                                  onSelected: (_) =>
                                      setState(() => _collectionId = c.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                  // ── Item list ──
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, i) {
                      final item = visible[i];
                      return _CatalogListRow(
                        item: item,
                        qty: ref.watch(
                          _cartProvider.select(
                            (c) => c
                                .firstWhere(
                                  (e) => e.item.id == item.id,
                                  orElse: () => CartEntry(item: item, qty: 0),
                                )
                                .qty,
                          ),
                        ),
                        onAdd: () => ref.read(_cartProvider.notifier).add(item),
                        onRemove: () =>
                            ref.read(_cartProvider.notifier).remove(item.id),
                        onTap: () => _details(context, item),
                      );
                    }, childCount: visible.length),
                  ),

                  // Extra bottom padding when cart bar is showing
                  if (cartTotal > 0)
                    const SliverToBoxAdapter(child: SizedBox(height: 80)),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ],
              ),

              // ── View order bar (floats above list) ──
              if (cartTotal > 0)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 20,
                  child: GestureDetector(
                    onTap: () => _openCart(context, ownerName),
                    child: Container(
                      height: 52,
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0xFF2C2C2E)
                            : const Color(0xFFEEEEF0),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'View cart ($cartTotal)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _openCart(BuildContext context, String ownerName) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CartSheet(
        ownerUid: widget.ownerUid,
        ownerName: ownerName,
        onCheckout: _checkout,
      ),
    );
  }

  /// From the cart to checkout and payment (shop_checkout_screen.dart).
  void _checkout(List<CartEntry> cart) {
    final cartNotifier = ref.read(_cartProvider.notifier);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ShopCheckoutScreen(
          sellerId: widget.ownerUid,
          chatId: widget.chatId,
          items: [
            for (final e in cart)
              ShopOrderItem(
                itemId: e.item.id,
                name: e.item.name,
                priceText: e.item.price,
                unitPrice: parsePrice(e.item.price) ?? 0,
                qty: e.qty,
                imagePath: e.item.imagePath,
              ),
          ],
          onPaid: cartNotifier.clear,
        ),
      ),
    );
  }

  void _details(BuildContext context, CatalogItem item) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ItemDetailSheet(item: item, ownerUid: widget.ownerUid),
    );
  }
}

// ─── Catalog header (cover photo + store name + about) ───────────────────────

class _CatalogHeader extends ConsumerWidget {
  const _CatalogHeader({this.profile, required this.ownerUid});
  final UserProfile? profile;
  final String ownerUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(ownerUid));
    final about = profile?.about ?? profile?.business?.autoReplyMessage ?? '';

    return Stack(
      children: [
        // Cover
        SizedBox(
          height: 180,
          width: double.infinity,
          child: profile?.photoPath != null
              ? StorageImage(
                  profile!.photoPath!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                )
              : Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1A1A2E),
                        Color(0xFF16213E),
                        Color(0xFF0F3460),
                      ],
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Ionicons.businessOutline,
                      size: 60,
                      color: Colors.white.withValues(alpha: 0.3),
                    ),
                  ),
                ),
        ),
        // Dark overlay at bottom for text legibility
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 100,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.65),
                ],
              ),
            ),
          ),
        ),
        // Name + chevron + about
        Positioned(
          bottom: 12,
          left: 16,
          right: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    name.isEmpty ? 'Store' : name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Ionicons.chevronForward,
                    size: 14,
                    color: Colors.white70,
                  ),
                ],
              ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  about,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Catalog list row ─────────────────────────────────────────────────────────

class _CatalogListRow extends StatelessWidget {
  const _CatalogListRow({
    required this.item,
    required this.qty,
    required this.onAdd,
    required this.onRemove,
    required this.onTap,
  });
  final CatalogItem item;
  final int qty;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF1C1C1E) : Colors.white;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        color: surface,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Thumbnail
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 60,
                height: 60,
                child: item.imagePath != null
                    ? StorageImage(item.imagePath!, fit: BoxFit.cover)
                    : Container(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        child: Icon(
                          Ionicons.imageOutline,
                          color: theme.colorScheme.primary,
                          size: 28,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            // Name + price
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.price.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.price,
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Qty stepper or + button
            qty > 0
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _QtyButton(icon: Ionicons.remove, onTap: onRemove),
                      SizedBox(
                        width: 28,
                        child: Text(
                          '$qty',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _QtyButton(icon: Ionicons.add, onTap: onAdd),
                    ],
                  )
                : _QtyButton(icon: Ionicons.add, onTap: onAdd),
          ],
        ),
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }
}

// ─── Item detail sheet ────────────────────────────────────────────────────────

class _ItemDetailSheet extends ConsumerWidget {
  const _ItemDetailSheet({required this.item, required this.ownerUid});
  final CatalogItem item;
  final String ownerUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final qty = ref.watch(
      _cartProvider.select(
        (c) => c
            .firstWhere(
              (e) => e.item.id == item.id,
              orElse: () => CartEntry(item: item, qty: 0),
            )
            .qty,
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (item.imagePath != null)
              AspectRatio(
                aspectRatio: 4 / 3,
                child: StorageImage(item.imagePath!, fit: BoxFit.cover),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                item.name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (item.price.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  item.price,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            if (item.description?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  item.description!,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: qty > 0
                  ? Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Ionicons.remove),
                            label: Text('$qty in cart'),
                            onPressed: () => ref
                                .read(_cartProvider.notifier)
                                .remove(item.id),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Ionicons.add),
                            label: const Text('Add more'),
                            onPressed: () =>
                                ref.read(_cartProvider.notifier).add(item),
                          ),
                        ),
                      ],
                    )
                  : FilledButton.icon(
                      icon: const Icon(Ionicons.cartOutline),
                      label: const Text('Add to order'),
                      onPressed: () {
                        ref.read(_cartProvider.notifier).add(item);
                        Navigator.pop(context);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Cart sheet ───────────────────────────────────────────────────────────────

class _CartSheet extends ConsumerWidget {
  const _CartSheet({required this.ownerUid, required this.ownerName, required this.onCheckout});
  final String ownerUid;
  final String ownerName;
  final void Function(List<CartEntry> cart) onCheckout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(_cartProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle + header
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Ionicons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        'Your cart',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            // Item count + "Add more"
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Text(
                    '${cart.fold(0, (s, e) => s + e.qty)} item${cart.fold(0, (s, e) => s + e.qty) == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'Add more',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Items
            for (final entry in cart)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 56,
                        height: 56,
                        child: entry.item.imagePath != null
                            ? StorageImage(
                                entry.item.imagePath!,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.1,
                                ),
                                child: Icon(
                                  Ionicons.imageOutline,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        entry.item.name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _QtyButton(
                          icon: Ionicons.remove,
                          onTap: () => ref
                              .read(_cartProvider.notifier)
                              .remove(entry.item.id),
                        ),
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${entry.qty}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        _QtyButton(
                          icon: Ionicons.add,
                          onTap: () =>
                              ref.read(_cartProvider.notifier).add(entry.item),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            // Footer
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xFF2C2C2E)
                      : const Color(0xFFF2F2F7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Text(
                        'Total',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      Text(
                        formatCurrency(cart.fold<double>(0, (s, e) => s + (parsePrice(e.item.price) ?? 0) * e.qty)),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: theme.colorScheme.primary),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      'Prices include VAT. Your name, number and order go to ${ownerName.isEmpty ? 'the business' : ownerName} so they can prepare and deliver it.',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(context); // the cart sheet
                  onCheckout(cart);
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: StadiumBorder(),
                ),
                child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Ionicons.lockClosed, size: 17),
                  SizedBox(width: 8),
                  Text('Checkout', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

}
