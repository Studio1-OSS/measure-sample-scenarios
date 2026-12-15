import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app_clock.dart';
import '../data/models.dart';
import '../logic/cart.dart';
import '../logic/delivery_slots.dart';
import '../state/app_state.dart';
import '../telemetry/release_info.dart';
import '../telemetry/tracing.dart';
import '../widgets/address_sheet.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  static const _tips = [0, 20, 30, 50];

  // One key per visit to checkout: retries of "Place order" reuse it, so the
  // backend never creates the same order twice.
  final _idempotencyKey = const Uuid().v4();

  late final AppState _state = AppScope.read(context);
  Cart get _cart => _state.cart;

  Quote? _quote;
  Capacity? _capacity;
  Object? _loadError;
  DeliverySlot? _selectedSlot;
  bool _placing = false;

  @override
  void initState() {
    super.initState();
    Measure.instance.trackEvent(
      name: 'checkout_started',
      attributes: AttributeBuilder()
          .add('restaurant_id', _cart.restaurant?.id ?? '')
          .add('cart_items', _cart.itemCount)
          .add('shorebird_patch', ReleaseInfo.current.patchNumber ?? 0)
          .build(),
    );
    _load();
  }

  /// Loads everything the checkout screen needs, traced as `checkout.load`.
  Future<void> _load() async {
    final span = startSpan('checkout.load')
      ..setAttributeInt('cart_items', _cart.itemCount)
      ..setAttributeString('restaurant_id', _cart.restaurant!.id);
    try {
      // Patch 2: the quote and the rider capacity don't depend on each
      // other, so fetch them at the same time instead of one after the other.
      final quoteRequest = _state.api.quote(_cart, parent: span);
      final capacityRequest = _state.api.capacity(
        _cart.restaurant!.id,
        parent: span,
      );
      await Future.wait([quoteRequest, capacityRequest]);
      final quote = await quoteRequest;
      final capacity = await capacityRequest;
      span.setCheckpoint('data_ready');
      if (!mounted) return;
      setState(() {
        _quote = quote;
        _capacity = capacity;
      });
      span.setStatus(SpanStatus.ok);
    } catch (error, stack) {
      span.setStatus(SpanStatus.error);
      Measure.instance.trackError(
        error,
        stack,
        attributes: ReleaseInfo.current.attributes,
      );
      if (mounted) setState(() => _loadError = error);
    } finally {
      // End after the frame that shows the loaded checkout, so the span
      // measures what the customer waited for.
      WidgetsBinding.instance.addPostFrameCallback((_) => span.end());
    }
  }

  Future<void> _placeOrder(DeliverySlot slot) async {
    final address = _state.address;
    if (address == null || _placing) return;
    setState(() => _placing = true);

    final now = AppClock.now();
    final span = startSpan('order.place')
      ..setAttributeBool('slot_after_midnight', isAfterMidnight(slot, now))
      ..setAttributeInt('cart_items', _cart.itemCount)
      ..setAttributeString('payment_method', _state.paymentMethod.wireName);
    try {
      final order = await _state.api.placeOrder(
        cart: _cart,
        slot: slot,
        address: address,
        paymentMethod: _state.paymentMethod,
        idempotencyKey: _idempotencyKey,
        parent: span,
      );
      span.setStatus(SpanStatus.ok);
      Measure.instance.trackEvent(
        name: 'order_placed',
        attributes: AttributeBuilder()
            .add('order_total', order.total)
            .add('slot_after_midnight', isAfterMidnight(slot, now))
            .add('payment_method', _state.paymentMethod.wireName)
            .add('shorebird_patch', ReleaseInfo.current.patchNumber ?? 0)
            .build(),
      );
      _cart.clear();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'Order'),
          builder: (_) => OrderScreen(orderId: order.id, justPlaced: true),
        ),
      );
    } catch (error, stack) {
      span.setStatus(SpanStatus.error);
      Measure.instance.trackError(
        error,
        stack,
        attributes: ReleaseInfo.current.attributes,
      );
      if (!mounted) return;
      setState(() => _placing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Couldn't place the order. Please try again."),
        ),
      );
    } finally {
      span.end();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final quote = _quote;
    final capacity = _capacity;
    final now = AppClock.now();

    // Slots depend on the time and on which slots riders have booked out.
    List<DeliverySlot> slots = const [];
    DeliverySlot? slot;
    if (capacity != null) {
      slots = deliverySlots(
        restaurant: _cart.restaurant!,
        now: now,
      ).skip(capacity.fullSlotCount).toList();
      slot = _selectedSlot ?? defaultSlot(slots, now);
    }
    final ready =
        quote != null && slot != null && state.address != null && !_placing;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Checkout'),
            Text(
              _cart.restaurant?.name ?? '',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: _buildBody(context, slots, slot, now),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: ready ? () => _placeOrder(slot!) : null,
            child: _placing
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    quote == null
                        ? 'Place order'
                        : 'Place order · ${formatRupees(quote.total + _cart.tip)}',
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<DeliverySlot> slots,
    DeliverySlot? selected,
    DateTime now,
  ) {
    if (_loadError != null) {
      return ErrorRetry(
        message: "Couldn't load prices for your cart.",
        onRetry: () {
          setState(() => _loadError = null);
          _load();
        },
      );
    }
    final quote = _quote;
    final capacity = _capacity;
    if (quote == null || capacity == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Checking prices and riders…'),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _ItemsSection(cart: _cart),
        const SizedBox(height: 12),
        _AddressSection(address: _state.address),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Delivery slot',
          trailing: Text(
            '${capacity.ridersAvailable} riders nearby',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          child: slots.isEmpty
              ? const Text(
                  'No delivery slots left tonight. Riders are fully booked '
                  'or the kitchen is about to close.',
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final slot in slots)
                      ChoiceChip(
                        label: Text(_slotLabel(slot, now)),
                        selected: slot == selected,
                        onSelected: (_) => setState(() => _selectedSlot = slot),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Tip your rider',
          child: Wrap(
            spacing: 8,
            children: [
              for (final tip in _tips)
                ChoiceChip(
                  label: Text(tip == 0 ? 'No tip' : formatRupees(tip)),
                  selected: _cart.tip == tip,
                  onSelected: (_) => setState(() => _cart.tip = tip),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _PaymentSection(state: _state),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Bill details',
          child: Column(
            children: [
              AmountRow('Item total', formatRupees(quote.subtotal)),
              AmountRow('Delivery fee', formatRupees(quote.deliveryFee)),
              if (quote.surgeFee > 0)
                AmountRow(
                  'New Year surge',
                  formatRupees(quote.surgeFee),
                  color: Theme.of(context).colorScheme.error,
                ),
              AmountRow('Platform fee', formatRupees(quote.platformFee)),
              AmountRow(
                'GST and restaurant charges',
                formatRupees(quote.taxes),
              ),
              if (quote.discount > 0)
                AmountRow(
                  'Offer discount',
                  formatRupees(-quote.discount),
                  color: Colors.green,
                ),
              if (_cart.tip > 0)
                AmountRow('Rider tip', formatRupees(_cart.tip)),
              const Divider(height: 20),
              AmountRow(
                'To pay',
                formatRupees(quote.total + _cart.tip),
                bold: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ItemsSection extends StatelessWidget {
  const _ItemsSection({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Your order',
      trailing: TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Add more'),
      ),
      child: Column(
        children: [
          for (final line in cart.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  VegMarker(veg: line.item.veg),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${line.qty} × ${line.item.name}')),
                  Text(formatRupees(line.item.price * line.qty)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({required this.address});

  final Address? address;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Deliver to ${address?.label ?? ''}',
      trailing: TextButton(
        onPressed: () => showAddressSheet(context),
        child: const Text('Change'),
      ),
      child: address == null
          ? const Text('Choose an address')
          // Addresses are personal data: always masked in Measure screenshots.
          : MsrMask(child: Text('${address!.line1}\n${address!.line2}')),
    );
  }
}

class _PaymentSection extends StatelessWidget {
  const _PaymentSection({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Pay with',
      child: RadioGroup<PaymentMethod>(
        groupValue: state.paymentMethod,
        onChanged: (method) {
          if (method != null) state.selectPaymentMethod(method);
        },
        child: Column(
          children: [
            for (final method in PaymentMethod.values)
              RadioListTile<PaymentMethod>(
                value: method,
                contentPadding: EdgeInsets.zero,
                title: Text(method.label),
                subtitle: Text(method.detail),
              ),
          ],
        ),
      ),
    );
  }
}

String _slotLabel(DeliverySlot slot, DateTime now) {
  final label = '${formatHhMm(slot.start)}–${formatHhMm(slot.end)}';
  return isAfterMidnight(slot, now) ? '$label (after midnight)' : label;
}
