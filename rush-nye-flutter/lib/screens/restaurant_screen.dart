import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import '../app_clock.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../widgets/cart_bar.dart';
import '../widgets/common.dart';
import '../widgets/restaurant_card.dart';

void openRestaurant(BuildContext context, Restaurant restaurant) {
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'Restaurant'),
      builder: (_) => RestaurantScreen(restaurant: restaurant),
    ),
  );
}

class RestaurantScreen extends StatefulWidget {
  const RestaurantScreen({super.key, required this.restaurant});

  final Restaurant restaurant;

  @override
  State<RestaurantScreen> createState() => _RestaurantScreenState();
}

class _RestaurantScreenState extends State<RestaurantScreen> {
  Future<List<MenuItem>>? _menu;
  bool _vegOnly = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _menu ??= AppScope.read(context).api.menu(widget.restaurant.id);
  }

  Future<void> _add(MenuItem item) async {
    final cart = AppScope.read(context).cart;
    if (cart.conflictsWith(widget.restaurant)) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace cart items?'),
          content: Text(
            'Your cart has items from ${cart.restaurant!.name}. '
            'Start a new cart with ${widget.restaurant.name}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    cart.add(widget.restaurant, item);
    Measure.instance.trackEvent(
      name: 'cart_item_added',
      attributes: AttributeBuilder()
          .add('restaurant_id', widget.restaurant.id)
          .add('item_id', item.id)
          .build(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.restaurant;
    final cart = AppScope.of(context).cart;
    final open = r.isOpenAt(AppClock.now());
    return Scaffold(
      body: FutureBuilder<List<MenuItem>>(
        future: _menu,
        builder: (context, snapshot) {
          final menu = snapshot.data;
          return CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                expandedHeight: 180,
                foregroundColor: Colors.white,
                backgroundColor: Color(r.accent),
                title: Text(r.name),
                titleTextStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
                flexibleSpace: FlexibleSpaceBar(
                  background: RestaurantBanner(restaurant: r, height: 260),
                ),
              ),
              SliverToBoxAdapter(
                child: _InfoCard(restaurant: r, open: open),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      const VegMarker(veg: true),
                      const SizedBox(width: 8),
                      const Text('Veg only'),
                      Switch(
                        value: _vegOnly || r.pureVeg,
                        onChanged: r.pureVeg
                            ? null
                            : (v) => setState(() => _vegOnly = v),
                      ),
                    ],
                  ),
                ),
              ),
              if (snapshot.hasError)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorRetry(
                    message: "Couldn't load the menu.",
                    onRetry: () => setState(
                      () =>
                          _menu = AppScope.read(context).api
                              .menu(widget.restaurant.id),
                    ),
                  ),
                )
              else if (menu == null)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                ListenableBuilder(
                  listenable: cart,
                  builder: (context, _) => SliverList.list(
                    children: [
                      for (final entry in _byCategory(menu).entries) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                          child: Text(
                            '${entry.key} (${entry.value.length})',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        for (final item in entry.value)
                          _MenuItemTile(
                            item: item,
                            enabled: open,
                            quantity: cart.restaurant?.id == r.id
                                ? cart.quantityOf(item)
                                : 0,
                            onAdd: () => _add(item),
                            onRemove: () => cart.remove(item),
                          ),
                      ],
                      const SizedBox(height: 96),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: const CartBar(),
    );
  }

  Map<String, List<MenuItem>> _byCategory(List<MenuItem> menu) {
    final grouped = <String, List<MenuItem>>{};
    for (final item in menu) {
      if (_vegOnly && !item.veg) continue;
      grouped.putIfAbsent(item.category, () => []).add(item);
    }
    return grouped;
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.restaurant, required this.open});

  final Restaurant restaurant;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final r = restaurant;
    final text = Theme.of(context).textTheme;
    final ratings = r.ratingCount >= 1000
        ? '${(r.ratingCount / 1000).toStringAsFixed(1)}K'
        : '${r.ratingCount}';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(r.cuisines.join(', '), style: text.bodyMedium),
                ),
                RatingBadge(rating: r.rating),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text('$ratings ratings', style: text.labelSmall),
            ),
            const Divider(height: 20),
            Row(
              children: [
                const Icon(Icons.timer_outlined, size: 18),
                const SizedBox(width: 6),
                Text('${r.etaMinutes} min · ${r.distanceKm} km'),
                const Spacer(),
                Text(
                  '${formatRupees(r.priceForTwo)} for two',
                  style: text.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.schedule,
                  size: 18,
                  color: open ? null : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                Text(
                  open
                      ? 'Open · closes ${r.closesAt.format()}'
                      : 'Closed · opens ${r.opensAt.format()}',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItemTile extends StatelessWidget {
  const _MenuItemTile({
    required this.item,
    required this.enabled,
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
  });

  final MenuItem item;
  final bool enabled;
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    VegMarker(veg: item.veg),
                    if (item.bestseller) ...[
                      const SizedBox(width: 8),
                      Text(
                        '★ Bestseller',
                        style: text.labelSmall?.copyWith(
                          color: const Color(0xFFD9822B),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.name,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(formatRupees(item.price), style: text.bodyMedium),
                const SizedBox(height: 6),
                Text(
                  item.description,
                  style: text.bodySmall?.copyWith(color: Colors.black54),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          enabled
              ? QuantityStepper(
                  quantity: quantity,
                  onAdd: onAdd,
                  onRemove: onRemove,
                )
              : Text('Closed', style: text.labelMedium),
        ],
      ),
    );
  }
}
