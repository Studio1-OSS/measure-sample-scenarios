import 'package:material_ui/material_ui.dart';

import '../app_clock.dart';
import '../data/models.dart';
import 'common.dart';

class RestaurantCard extends StatelessWidget {
  const RestaurantCard({
    super.key,
    required this.restaurant,
    required this.onTap,
  });

  final Restaurant restaurant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = AppClock.now();
    final open = restaurant.isOpenAt(now);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RestaurantBanner(
              restaurant: restaurant,
              height: 132,
              dimmed: !open,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          restaurant.name,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      RatingBadge(rating: restaurant.rating),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    restaurant.cuisines.join(' · '),
                    style: text.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    open
                        ? '${restaurant.etaMinutes} min · ${restaurant.distanceKm} km · '
                              '${formatRupees(restaurant.priceForTwo)} for two · '
                              'closes ${restaurant.closesAt.format()}'
                        : 'Closed · opens ${restaurant.opensAt.format()}',
                    style: text.bodySmall?.copyWith(
                      color: open ? null : Theme.of(context).colorScheme.error,
                    ),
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

/// A banner in the restaurant's brand colour with its initials and offer.
/// The demo ships no images, so this stands in for food photography.
class RestaurantBanner extends StatelessWidget {
  const RestaurantBanner({
    super.key,
    required this.restaurant,
    required this.height,
    this.dimmed = false,
  });

  final Restaurant restaurant;
  final double height;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final accent = Color(restaurant.accent);
    final initials = restaurant.name
        .split(RegExp(r'[\s&]+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join();
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent, Color.lerp(accent, Colors.black, 0.45)!],
        ),
      ),
      foregroundDecoration: dimmed
          ? const BoxDecoration(
              color: Color(0x99FFFFFF),
              backgroundBlendMode: BlendMode.saturation,
            )
          : null,
      child: Stack(
        children: [
          Positioned(
            right: -10,
            bottom: -28,
            child: Text(
              initials,
              style: TextStyle(
                fontSize: height * 0.9,
                fontWeight: FontWeight.w900,
                color: Colors.white.withValues(alpha: 0.13),
              ),
            ),
          ),
          if (restaurant.offer != null)
            Positioned(
              left: 12,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.local_offer_rounded, size: 14, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      restaurant.offer!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (restaurant.pureVeg)
            const Positioned(
              right: 12,
              top: 12,
              child: _Pill(icon: Icons.eco_rounded, label: 'Pure veg'),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.white),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
      ],
    ),
  );
}
