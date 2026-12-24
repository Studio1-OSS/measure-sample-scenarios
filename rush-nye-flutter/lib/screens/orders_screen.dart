import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => OrdersScreenState();
}

class OrdersScreenState extends State<OrdersScreen> {
  Future<List<Order>>? _orders;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _orders ??= AppScope.read(context).api.orders();
  }

  Future<void> refresh() async {
    final next = AppScope.read(context).api.orders();
    setState(() => _orders = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your orders')),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: FutureBuilder<List<Order>>(
          future: _orders,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ErrorRetry(
                message: "Couldn't load your orders.",
                onRetry: refresh,
              );
            }
            final orders = snapshot.data;
            if (orders == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (orders.isEmpty) {
              return const Center(child: Text('No orders yet'));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) => _OrderCard(order: orders[i]),
            );
          },
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final delivered = order.status == OrderStatus.delivered;
    final placed = order.placedAt;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Order'),
            builder: (_) => OrderScreen(orderId: order.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.restaurantName,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Chip(
                    label: Text(delivered ? 'Delivered' : order.status.label),
                    avatar: Icon(
                      delivered ? Icons.check : Icons.delivery_dining,
                      size: 16,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                order.lines.map((l) => '${l.qty} × ${l.name}').join(', '),
                style: text.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Text(
                    '${placed.day} ${months[placed.month - 1]}, ${formatHhMm(placed)}',
                    style: text.bodySmall,
                  ),
                  const Spacer(),
                  Text(
                    formatRupees(order.total),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
