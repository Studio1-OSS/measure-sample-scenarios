import '../data/models.dart';

class DeliverySlot {
  const DeliverySlot(this.start, this.end);

  final DateTime start;
  final DateTime end;

  @override
  bool operator ==(Object other) =>
      other is DeliverySlot && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'DeliverySlot($start - $end)';
}

const slotLength = Duration(minutes: 30);

/// When the kitchen's current service ends. For a kitchen that closes after
/// midnight, at 23:42 that is 01:00 tomorrow, and at 00:20 it is 01:00 today.
DateTime closingTimeFor(Restaurant restaurant, DateTime now) {
  final closesToday = restaurant.closesAt.on(now);
  if (!restaurant.closesAfterMidnight) return closesToday;
  return now.isBefore(closesToday)
      ? closesToday
      : closesToday.add(const Duration(days: 1));
}

/// Up to [count] half-hour delivery slots, starting once the kitchen has had
/// its prep time and stopping at closing time.
List<DeliverySlot> deliverySlots({
  required Restaurant restaurant,
  required DateTime now,
  int count = 4,
}) {
  final closing = closingTimeFor(restaurant, now);
  var start = _roundUpToHalfHour(
    now.add(Duration(minutes: restaurant.prepMinutes)),
  );
  final slots = <DeliverySlot>[];
  while (slots.length < count && !start.add(slotLength).isAfter(closing)) {
    slots.add(DeliverySlot(start, start.add(slotLength)));
    start = start.add(slotLength);
  }
  return slots;
}

/// The slot the checkout screen selects for the customer: the earliest one.
///
/// Returns null when there is no slot left, for example when the kitchen is
/// about to close or riders are booked for every remaining slot.
///
/// Patch 1: this used to pick "the earliest slot tonight" with `firstWhere`,
/// which threw a StateError whenever every slot started after midnight.
DeliverySlot? defaultSlot(List<DeliverySlot> slots, DateTime now) {
  return slots.isEmpty ? null : slots.first;
}

bool isAfterMidnight(DeliverySlot slot, DateTime now) =>
    !_sameDay(slot.start, now);

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _roundUpToHalfHour(DateTime t) {
  final base = DateTime(t.year, t.month, t.day, t.hour);
  if (t.minute == 0 && t.second == 0) return base;
  return t.minute <= 30
      ? base.add(const Duration(minutes: 30))
      : base.add(const Duration(hours: 1));
}
