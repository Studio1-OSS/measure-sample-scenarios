import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/rush_api.dart';
import '../logic/cart.dart';

/// App-wide state: the cart, the delivery address and the payment method.
class AppState extends ChangeNotifier {
  AppState(this.api);

  final RushApi api;
  final Cart cart = Cart();

  List<Address> _addresses = const [];
  Address? _address;
  PaymentMethod _paymentMethod = PaymentMethod.upi;

  List<Address> get addresses => _addresses;
  Address? get address => _address;
  PaymentMethod get paymentMethod => _paymentMethod;

  Future<void> loadAddresses() async {
    _addresses = await api.addresses();
    _address ??= _addresses.isEmpty ? null : _addresses.first;
    notifyListeners();
  }

  void selectAddress(Address address) {
    _address = address;
    notifyListeners();
  }

  void selectPaymentMethod(PaymentMethod method) {
    _paymentMethod = method;
    notifyListeners();
  }

  @override
  void dispose() {
    cart.dispose();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Reads the state without rebuilding when it changes. Use in callbacks.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
