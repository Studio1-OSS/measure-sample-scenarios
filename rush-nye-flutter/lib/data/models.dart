/// A wall-clock time like 01:00, used for opening and closing hours.
class ClockTime {
  const ClockTime(this.hour, this.minute);

  factory ClockTime.parse(String hhmm) {
    final parts = hhmm.split(':');
    return ClockTime(int.parse(parts[0]), int.parse(parts[1]));
  }

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  /// This time on the calendar day of [day].
  DateTime on(DateTime day) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  String format() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

class Restaurant {
  const Restaurant({
    required this.id,
    required this.name,
    required this.cuisines,
    required this.rating,
    required this.ratingCount,
    required this.priceForTwo,
    required this.distanceKm,
    required this.prepMinutes,
    required this.opensAt,
    required this.closesAt,
    required this.pureVeg,
    required this.accent,
    this.offer,
    this.tags = const [],
  });

  factory Restaurant.fromJson(Map<String, dynamic> json) => Restaurant(
    id: json['id'] as String,
    name: json['name'] as String,
    cuisines: (json['cuisines'] as List).cast<String>(),
    rating: (json['rating'] as num).toDouble(),
    ratingCount: json['ratingCount'] as int,
    priceForTwo: json['priceForTwo'] as int,
    distanceKm: (json['distanceKm'] as num).toDouble(),
    prepMinutes: json['prepMinutes'] as int,
    opensAt: ClockTime.parse(json['opensAt'] as String),
    closesAt: ClockTime.parse(json['closesAt'] as String),
    pureVeg: json['pureVeg'] as bool,
    accent:
        int.parse((json['accent'] as String).substring(1), radix: 16) |
        0xFF000000,
    offer: json['offer'] as String?,
    tags: (json['tags'] as List).cast<String>(),
  );

  final String id;
  final String name;
  final List<String> cuisines;
  final double rating;
  final int ratingCount;
  final int priceForTwo;
  final double distanceKm;
  final int prepMinutes;
  final ClockTime opensAt;
  final ClockTime closesAt;
  final bool pureVeg;

  /// Brand colour as ARGB.
  final int accent;
  final String? offer;
  final List<String> tags;

  /// True for kitchens that close after midnight, like 16:00 to 02:00.
  bool get closesAfterMidnight => closesAt.minutesOfDay < opensAt.minutesOfDay;

  /// Rough door-to-door estimate shown on cards: prep plus ride time.
  int get etaMinutes => prepMinutes + (distanceKm * 4).round() + 5;

  bool isOpenAt(DateTime now) {
    final minutes = now.hour * 60 + now.minute;
    if (closesAfterMidnight) {
      return minutes >= opensAt.minutesOfDay || minutes < closesAt.minutesOfDay;
    }
    return minutes >= opensAt.minutesOfDay && minutes < closesAt.minutesOfDay;
  }
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.category,
    required this.name,
    required this.price,
    required this.veg,
    required this.description,
    this.bestseller = false,
  });

  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
    id: json['id'] as String,
    category: json['category'] as String,
    name: json['name'] as String,
    price: json['price'] as int,
    veg: json['veg'] as bool,
    description: json['description'] as String,
    bestseller: json['bestseller'] as bool? ?? false,
  );

  final String id;
  final String category;
  final String name;
  final int price;
  final bool veg;
  final String description;
  final bool bestseller;
}

class Address {
  const Address({
    required this.id,
    required this.label,
    required this.line1,
    required this.line2,
  });

  factory Address.fromJson(Map<String, dynamic> json) => Address(
    id: json['id'] as String,
    label: json['label'] as String,
    line1: json['line1'] as String,
    line2: json['line2'] as String,
  );

  final String id;
  final String label;
  final String line1;
  final String line2;
}

enum PaymentMethod {
  upi('upi', 'UPI', 'Pay with any UPI app'),
  card('card', 'Credit or debit card', 'Visa •••• 4417'),
  cash(
    'cash',
    'Cash on delivery',
    'Keep exact change, riders are busy tonight',
  );

  const PaymentMethod(this.wireName, this.label, this.detail);

  final String wireName;
  final String label;
  final String detail;

  static PaymentMethod fromWire(String value) =>
      values.firstWhere((m) => m.wireName == value, orElse: () => upi);
}

/// Prices for a cart. Excludes the tip, which the app adds on its own so the
/// customer can change it without another round trip.
class Quote {
  const Quote({
    required this.subtotal,
    required this.deliveryFee,
    required this.surgeFee,
    required this.platformFee,
    required this.taxes,
    required this.discount,
    required this.total,
  });

  factory Quote.fromJson(Map<String, dynamic> json) => Quote(
    subtotal: json['subtotal'] as int,
    deliveryFee: json['deliveryFee'] as int,
    surgeFee: json['surgeFee'] as int,
    platformFee: json['platformFee'] as int,
    taxes: json['taxes'] as int,
    discount: json['discount'] as int,
    total: json['total'] as int,
  );

  final int subtotal;
  final int deliveryFee;
  final int surgeFee;
  final int platformFee;
  final int taxes;
  final int discount;
  final int total;
}

class Capacity {
  const Capacity({required this.ridersAvailable, required this.fullSlotCount});

  factory Capacity.fromJson(Map<String, dynamic> json) => Capacity(
    ridersAvailable: json['ridersAvailable'] as int,
    fullSlotCount: json['fullSlotCount'] as int,
  );

  final int ridersAvailable;

  /// How many of the earliest slots have no riders left.
  final int fullSlotCount;
}

enum OrderStatus {
  placed('placed', 'Order placed'),
  preparing('preparing', 'Preparing your food'),
  outForDelivery('out_for_delivery', 'Out for delivery'),
  delivered('delivered', 'Delivered');

  const OrderStatus(this.wireName, this.label);

  final String wireName;
  final String label;

  static OrderStatus fromWire(String value) =>
      values.firstWhere((s) => s.wireName == value, orElse: () => placed);
}

class OrderLine {
  const OrderLine({
    required this.name,
    required this.price,
    required this.veg,
    required this.qty,
  });

  factory OrderLine.fromJson(Map<String, dynamic> json) => OrderLine(
    name: json['name'] as String,
    price: json['price'] as int,
    veg: json['veg'] as bool,
    qty: json['qty'] as int,
  );

  final String name;
  final int price;
  final bool veg;
  final int qty;
}

class Rider {
  const Rider({
    required this.name,
    required this.vehicle,
    required this.rating,
  });

  factory Rider.fromJson(Map<String, dynamic> json) => Rider(
    name: json['name'] as String,
    vehicle: json['vehicle'] as String,
    rating: (json['rating'] as num).toDouble(),
  );

  final String name;
  final String vehicle;
  final double rating;
}

class Order {
  const Order({
    required this.id,
    required this.restaurantId,
    required this.restaurantName,
    required this.lines,
    required this.total,
    required this.tip,
    required this.address,
    required this.paymentMethod,
    required this.placedAt,
    required this.status,
    required this.rider,
    this.slot,
  });

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as String,
    restaurantId: json['restaurantId'] as String,
    restaurantName: json['restaurantName'] as String,
    lines: [
      for (final l in json['lines'] as List)
        OrderLine.fromJson(l as Map<String, dynamic>),
    ],
    total: json['total'] as int,
    tip: json['tip'] as int? ?? 0,
    address: Address.fromJson(json['address'] as Map<String, dynamic>),
    paymentMethod: PaymentMethod.fromWire(json['paymentMethod'] as String),
    placedAt: DateTime.fromMillisecondsSinceEpoch(json['placedAt'] as int),
    status: OrderStatus.fromWire(json['status'] as String),
    rider: Rider.fromJson(json['rider'] as Map<String, dynamic>),
    slot: json['slot'] == null ? null : DateTime.parse(json['slot'] as String),
  );

  final String id;
  final String restaurantId;
  final String restaurantName;
  final List<OrderLine> lines;
  final int total;
  final int tip;
  final Address address;
  final PaymentMethod paymentMethod;
  final DateTime placedAt;
  final OrderStatus status;
  final Rider rider;
  final DateTime? slot;

  int get itemCount => lines.fold(0, (sum, l) => sum + l.qty);
}

String formatRupees(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '${negative ? '−' : ''}₹$buffer';
}

String formatHhMm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
