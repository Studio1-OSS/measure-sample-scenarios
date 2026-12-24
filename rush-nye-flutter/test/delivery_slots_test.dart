import 'package:flutter_test/flutter_test.dart';
import 'package:rush/data/models.dart';
import 'package:rush/logic/delivery_slots.dart';

const biryani = Restaurant(
  id: 'midnight-biryani',
  name: 'Midnight Biryani Co.',
  cuisines: ['Biryani'],
  rating: 4.3,
  ratingCount: 31500,
  priceForTwo: 650,
  distanceKm: 3.2,
  prepMinutes: 25,
  opensAt: ClockTime(12, 0),
  closesAt: ClockTime(1, 0),
  pureVeg: false,
  accent: 0xFF7B2D26,
);

void main() {
  group('closingTimeFor', () {
    test('a kitchen closing at 01:00 closes tomorrow when it is evening', () {
      final now = DateTime(2026, 12, 31, 20, 0);
      expect(closingTimeFor(biryani, now), DateTime(2027, 1, 1, 1, 0));
    });

    test('and closes today when it is already past midnight', () {
      final now = DateTime(2027, 1, 1, 0, 20);
      expect(closingTimeFor(biryani, now), DateTime(2027, 1, 1, 1, 0));
    });
  });

  group('deliverySlots', () {
    test('start after prep time, rounded up to the half hour', () {
      final slots = deliverySlots(
        restaurant: biryani,
        now: DateTime(2026, 12, 31, 20, 10),
      );
      expect(slots.first.start, DateTime(2026, 12, 31, 21, 0));
      expect(slots, hasLength(4));
    });

    test('stop at closing time', () {
      final slots = deliverySlots(
        restaurant: biryani,
        now: DateTime(2026, 12, 31, 23, 42),
      );
      expect(slots.map((s) => s.start), [DateTime(2027, 1, 1, 0, 30)]);
    });
  });

  group('defaultSlot', () {
    test('picks the earliest slot', () {
      final now = DateTime(2026, 12, 31, 20, 10);
      final slots = deliverySlots(restaurant: biryani, now: now);
      expect(defaultSlot(slots, now), slots.first);
    });

    // The New Year's Eve bug: at 23:42 the only slot starts after midnight.
    test('picks a slot after midnight when none is left tonight', () {
      final now = DateTime(2026, 12, 31, 23, 42);
      final slots = deliverySlots(restaurant: biryani, now: now);
      expect(defaultSlot(slots, now)?.start, DateTime(2027, 1, 1, 0, 30));
    });

    test('returns null when no slot is left', () {
      expect(defaultSlot(const [], DateTime(2026, 12, 31, 23, 42)), isNull);
    });
  });

  group('Restaurant.isOpenAt', () {
    test('is open after midnight for a kitchen closing at 01:00', () {
      expect(biryani.isOpenAt(DateTime(2027, 1, 1, 0, 40)), isTrue);
      expect(biryani.isOpenAt(DateTime(2027, 1, 1, 1, 0)), isFalse);
      expect(biryani.isOpenAt(DateTime(2026, 12, 31, 23, 0)), isTrue);
    });
  });
}
