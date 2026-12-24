import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_clock.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../widgets/address_sheet.dart';
import '../widgets/common.dart';
import '../widgets/restaurant_card.dart';
import 'restaurant_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onSearchTap});

  final VoidCallback onSearchTap;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _filters = [
    'All',
    'Open late',
    'Party packs',
    'Pure veg',
    'Biryani',
    'Momos',
    'Pizza',
    'Desserts',
  ];

  Future<List<Restaurant>>? _restaurants;
  String _filter = 'All';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restaurants ??= AppScope.read(context).api.restaurants();
  }

  Future<void> _refresh() async {
    final next = AppScope.read(context).api.restaurants();
    setState(() => _restaurants = next);
    await next;
  }

  bool _matches(Restaurant r) => switch (_filter) {
    'All' => true,
    'Pure veg' => r.pureVeg,
    'Open late' || 'Party packs' => r.tags.contains(_filter),
    _ => r.cuisines.contains(_filter),
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _AddressHeader(address: state.address)),
            SliverToBoxAdapter(child: _SearchField(onTap: widget.onSearchTap)),
            const SliverToBoxAdapter(child: _CountdownBanner()),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  itemCount: _filters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => FilterChip(
                    label: Text(_filters[i]),
                    selected: _filter == _filters[i],
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = _filters[i]),
                  ),
                ),
              ),
            ),
            FutureBuilder<List<Restaurant>>(
              future: _restaurants,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: ErrorRetry(
                      message: "Couldn't load restaurants.",
                      onRetry: _refresh,
                    ),
                  );
                }
                final all = snapshot.data;
                if (all == null) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final now = AppClock.now();
                final shown = all.where(_matches).toList()
                  ..sort(
                    (a, b) =>
                        (b.isOpenAt(now) ? 1 : 0) - (a.isOpenAt(now) ? 1 : 0),
                  );
                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  sliver: SliverList.separated(
                    itemCount: shown.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(height: 16),
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        final openCount = shown
                            .where((r) => r.isOpenAt(now))
                            .length;
                        return Text(
                          '$openCount restaurants delivering to you',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        );
                      }
                      final r = shown[i - 1];
                      return RestaurantCard(
                        restaurant: r,
                        onTap: () => openRestaurant(context, r),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AddressHeader extends StatelessWidget {
  const _AddressHeader({required this.address});

  final Address? address;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => showAddressSheet(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(
          children: [
            Icon(
              Icons.location_on,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        address?.label ?? 'Choose address',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down),
                    ],
                  ),
                  if (address != null)
                    Text(
                      address!.line2,
                      style: text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search),
              SizedBox(width: 10),
              Text(
                'Search for "biryani" or "momos"',
                style: TextStyle(color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Counts down to midnight on New Year's Eve. Reads [AppClock], so it follows
/// the RUSH_NOW override.
class _CountdownBanner extends StatefulWidget {
  const _CountdownBanner();

  @override
  State<_CountdownBanner> createState() => _CountdownBannerState();
}

class _CountdownBannerState extends State<_CountdownBanner> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = AppClock.now();
    final String title;
    final String subtitle;
    if (now.month == 12 && now.day == 31) {
      final left = DateTime(now.year + 1).difference(now);
      String two(int n) => n.toString().padLeft(2, '0');
      title =
          '${two(left.inHours)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)} to midnight';
      subtitle = 'Order now. Riders are busy tonight, so slots fill fast.';
    } else if (now.month == 1 && now.day == 1) {
      title = 'Happy New Year!';
      subtitle = 'Late-night kitchens are open till 2 AM.';
    } else {
      title = 'Late-night cravings?';
      subtitle = 'Kitchens near you are open till 2 AM.';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [Color(0xFF1D1B4B), Color(0xFF5B2A86), Color(0xFFE23744)],
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.celebration, color: Colors.amberAccent, size: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
