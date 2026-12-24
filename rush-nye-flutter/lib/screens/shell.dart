import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import '../widgets/cart_bar.dart';
import 'account_screen.dart';
import 'home_screen.dart';
import 'orders_screen.dart';
import 'search_screen.dart';

/// Bottom navigation with four tabs. Tabs are not routes, so screen views are
/// reported to Measure by hand when the tab changes.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _tabNames = ['Home', 'Search', 'Orders', 'Account'];
  int _index = 0;
  final _ordersKey = GlobalKey<OrdersScreenState>();

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    Measure.instance.trackScreenViewEvent(name: _tabNames[index]);
    if (index == 2) _ordersKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(onSearchTap: () => _select(1)),
          const SearchScreen(),
          OrdersScreen(key: _ordersKey),
          const AccountScreen(),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_index < 2) const CartBar(),
          NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.delivery_dining_outlined),
                selectedIcon: Icon(Icons.delivery_dining),
                label: 'Delivery',
              ),
              NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long),
                label: 'Orders',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'Account',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
