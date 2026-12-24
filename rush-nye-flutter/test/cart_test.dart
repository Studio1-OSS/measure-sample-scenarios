import 'package:flutter_test/flutter_test.dart';
import 'package:rush/data/models.dart';
import 'package:rush/logic/cart.dart';

import 'delivery_slots_test.dart' show biryani;

const momos = Restaurant(
  id: 'firecracker-momos',
  name: 'Firecracker Momos',
  cuisines: ['Momos'],
  rating: 4.5,
  ratingCount: 12800,
  priceForTwo: 400,
  distanceKm: 1.8,
  prepMinutes: 15,
  opensAt: ClockTime(16, 0),
  closesAt: ClockTime(2, 0),
  pureVeg: false,
  accent: 0xFFE4572E,
);

const biryaniItem = MenuItem(
  id: 'mb-1',
  category: 'Biryani',
  name: 'Biryani',
  price: 349,
  veg: false,
  description: '',
);
const momoItem = MenuItem(
  id: 'fm-1',
  category: 'Steamed',
  name: 'Momos',
  price: 199,
  veg: false,
  description: '',
);

void main() {
  test('adds and removes items', () {
    final cart = Cart()
      ..add(biryani, biryaniItem)
      ..add(biryani, biryaniItem);
    expect(cart.itemCount, 2);
    expect(cart.subtotal, 698);
    cart.remove(biryaniItem);
    expect(cart.quantityOf(biryaniItem), 1);
  });

  test('holds one restaurant at a time', () {
    final cart = Cart()..add(biryani, biryaniItem);
    expect(cart.conflictsWith(momos), isTrue);
    cart.add(momos, momoItem);
    expect(cart.restaurant, momos);
    expect(cart.lines.map((l) => l.item.id), ['fm-1']);
  });

  test('formats rupees with grouping', () {
    expect(formatRupees(1569), '₹1,569');
    expect(formatRupees(-100), '−₹100');
  });
}
