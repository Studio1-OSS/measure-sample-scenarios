import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../telemetry/bug_report.dart';
import '../widgets/common.dart';

/// Live tracking for one order. Polls the backend every 5 seconds until the
/// order is delivered.
class OrderScreen extends StatefulWidget {
  const OrderScreen({
    super.key,
    required this.orderId,
    this.justPlaced = false,
  });

  final String orderId;
  final bool justPlaced;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Order? _order;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final order = await AppScope.read(context).api.order(widget.orderId);
      if (!mounted) return;
      setState(() => _order = order);
      if (order.status == OrderStatus.delivered) _timer?.cancel();
    } catch (_) {
      // A missed poll is fine; the next tick retries.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    return Scaffold(
      appBar: AppBar(
        title: Text(order?.restaurantName ?? 'Your order'),
        actions: [
          TextButton.icon(
            onPressed: () => openBugReport(
              context,
              attributes: {'order_id': widget.orderId},
            ),
            icon: const Icon(Icons.support_agent),
            label: const Text('Help'),
          ),
        ],
      ),
      body: order == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _StatusHeader(order: order, justPlaced: widget.justPlaced),
                const SizedBox(height: 12),
                SectionCard(child: _Timeline(status: order.status)),
                const SizedBox(height: 12),
                if (order.status != OrderStatus.delivered) ...[
                  _RiderCard(rider: order.rider, status: order.status),
                  const SizedBox(height: 12),
                ],
                SectionCard(
                  title: 'Order #${order.id}',
                  child: Column(
                    children: [
                      for (final line in order.lines)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              VegMarker(veg: line.veg),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text('${line.qty} × ${line.name}'),
                              ),
                              Text(formatRupees(line.price * line.qty)),
                            ],
                          ),
                        ),
                      const Divider(height: 20),
                      AmountRow(
                        'Paid via ${order.paymentMethod.label}',
                        formatRupees(order.total),
                        bold: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Delivering to ${order.address.label}',
                  child: MsrMask(
                    child: Text(
                      '${order.address.line1}\n${order.address.line2}',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _StatusHeader extends StatelessWidget {
  const _StatusHeader({required this.order, required this.justPlaced});

  final Order order;
  final bool justPlaced;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final delivered = order.status == OrderStatus.delivered;
    final slot = order.slot;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: delivered ? const Color(0xFF1B8A3A) : scheme.primary,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (justPlaced && order.status == OrderStatus.placed)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'Thanks! The restaurant has your order.',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          Text(
            order.status.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            delivered
                ? 'Enjoy your meal, and happy New Year!'
                : slot == null
                ? 'Arriving soon'
                : 'Arriving ${formatHhMm(slot)}–${formatHhMm(slot.add(const Duration(minutes: 30)))}',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.status});

  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final step in OrderStatus.values)
          Row(
            children: [
              Icon(
                step.index <= status.index
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: step.index <= status.index
                    ? scheme.primary
                    : scheme.outline,
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  step.label,
                  style: TextStyle(
                    fontWeight: step == status
                        ? FontWeight.w700
                        : FontWeight.w400,
                    color: step.index <= status.index ? null : scheme.outline,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _RiderCard extends StatelessWidget {
  const _RiderCard({required this.rider, required this.status});

  final Rider rider;
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Row(
        children: [
          const CircleAvatar(radius: 22, child: Icon(Icons.two_wheeler)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status == OrderStatus.outForDelivery
                      ? '${rider.name} is on the way'
                      : '${rider.name} will pick up your order',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${rider.vehicle} · ★ ${rider.rating}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Calling is disabled in the demo.')),
            ),
            icon: const Icon(Icons.call),
          ),
        ],
      ),
    );
  }
}
