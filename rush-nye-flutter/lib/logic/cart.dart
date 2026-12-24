import 'package:flutter/foundation.dart';

import '../data/models.dart';

/// The customer's cart. Like most delivery apps, a cart holds items from one
/// restaurant at a time.
class Cart extends ChangeNotifier {
  Restaurant? _restaurant;
  final Map<String, ({MenuItem item, int qty})> _lines = {};
  int _tip = 0;

  Restaurant? get restaurant => _restaurant;

  List<({MenuItem item, int qty})> get lines => _lines.values.toList();

  bool get isEmpty => _lines.isEmpty;

  int get itemCount => _lines.values.fold(0, (sum, l) => sum + l.qty);

  int get subtotal =>
      _lines.values.fold(0, (sum, l) => sum + l.item.price * l.qty);

  int get tip => _tip;

  set tip(int value) {
    _tip = value;
    notifyListeners();
  }

  int quantityOf(MenuItem item) => _lines[item.id]?.qty ?? 0;

  /// Whether adding from [restaurant] would replace items from another one.
  bool conflictsWith(Restaurant restaurant) =>
      _restaurant != null &&
      _restaurant!.id != restaurant.id &&
      _lines.isNotEmpty;

  void add(Restaurant restaurant, MenuItem item) {
    if (conflictsWith(restaurant)) _lines.clear();
    _restaurant = restaurant;
    _lines[item.id] = (item: item, qty: quantityOf(item) + 1);
    notifyListeners();
  }

  void remove(MenuItem item) {
    final qty = quantityOf(item);
    if (qty <= 1) {
      _lines.remove(item.id);
    } else {
      _lines[item.id] = (item: item, qty: qty - 1);
    }
    if (_lines.isEmpty) _tip = 0;
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    _restaurant = null;
    _tip = 0;
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {
    'restaurantId': _restaurant?.id,
    'lines': [
      for (final l in _lines.values) {'itemId': l.item.id, 'qty': l.qty},
    ],
  };
}
