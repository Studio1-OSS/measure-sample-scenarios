# Hotfixing a Flutter app on New Year's Eve with Shorebird and Measure

New Year's Eve is the busiest night of the year for food delivery, and the order peak lands in the last two hours before midnight. If checkout breaks at 22:30, you can't wait two days for App Store review. By then the night is over.

The bug in this story doesn't even crash the app. Your crash-free rate stays at 100% while nobody can pay.

This tutorial follows one bad New Year's Eve for a Flutter delivery app called Rush:

- **22:15:** Checkout stops working for some customers.
- **The fix:** We find the cause with [Measure](https://measure.sh) and ship it as a [Shorebird](https://shorebird.dev) code push patch.
- **The proof:** Measure confirms that the error stopped on patched devices.
- **The follow-up:** Measure's checkout trace shows a slow screen, so a second patch speeds it up.

The code is in this repository. `release-1.0.0` is the store release, and `patch-1` and `patch-2` are the two Shorebird patches.

## The app

Rush is a food delivery app with the screens you'd expect:

- **Delivery:** restaurants near the selected address, a countdown to midnight, and filters such as "Open late" and "Pure veg".
- **Restaurant:** the menu grouped by category, with veg markers, bestsellers and a veg-only switch. The cart holds one restaurant at a time.
- **Checkout:** items, delivery address, delivery slot, rider tip, payment method and the bill.
- **Order tracking:** a live status timeline, the rider, and a **Help** button.
- **Search**, **Orders** (past orders) and **Account**.

![Rush: home, menu, checkout and order tracking](screenshots/app-tour.png)

The checkout screen needs two things from the backend before it can show a price:

- a **price quote**, which includes the New Year surge fee;
- **rider capacity**: how many of the next delivery slots still have riders free.

The mock backend in `server/rush_server.mjs` behaves like a real one on New Year's Eve. The quote takes about 2.3 seconds, rider capacity takes about 1.4 seconds, and the first two delivery slots are booked out.

```bash
node server/rush_server.mjs            # New Year's Eve
SURGE=0 node server/rush_server.mjs    # a normal Tuesday
```

The app reads the time from `AppClock`, so the evening can be replayed at any hour:

```bash
flutter run --dart-define=RUSH_NOW=2026-12-31T23:42:00
```

## Setting up Measure

Add the SDK:

```yaml
dependencies:
  measure_flutter: ^0.10.1
```

Initialize it around `runApp`, and add `MsrNavigatorObserver` so screen views show up in session timelines:

```dart
Future<void> main() async {
  await Measure.instance.init(
    () async {
      await ReleaseInfo.load();
      ReleaseInfo.current.report();
      final state = AppState(RushApi());
      runApp(MeasureWidget(child: RushApp(state: state)));
    },
    config: const MeasureConfig(),
  );
}
```

```dart
MaterialApp(
  navigatorObservers: [MsrNavigatorObserver()],
  home: const Shell(),
)
```

Every pushed route has a name (`Restaurant`, `Checkout`, `Order`), so the screen views in a session read like the customer's path through the app. The bottom tabs don't push routes, so `Shell` reports them itself with `Measure.instance.trackScreenViewEvent(name: 'Search')`.

The Flutter SDK runs on top of Measure's native SDKs:

- **Android:** Initialize Measure in `Application.onCreate` (see `RushApplication.kt`) and apply the `sh.measure.android.gradle` plugin.
- **iOS:** Initialize it in `AppDelegate`.

The [Flutter setup guide](https://measure.sh/docs/getting-started/flutter) covers both. Each platform needs its own app and API key in Measure.

### Tag everything with the Shorebird patch number

This is the part that's specific to code push. A Shorebird patch does not change your app's version name or build number. In Measure, devices on the 1.0.0 release, patch 1 and patch 2 all report `1.0.0 (1)`. To compare before and after a patch, we have to record the patch number ourselves.

The `shorebird_code_push` package reads it from the local updater, with no network call:

```dart
class ReleaseInfo {
  static Future<void> load() async {
    final updater = ShorebirdUpdater();
    if (!updater.isAvailable) return; // not a Shorebird build, e.g. flutter run
    final patch = await updater.readCurrentPatch();
    current = ReleaseInfo._(patch?.number);
  }

  Map<String, AttributeValue> get attributes => AttributeBuilder()
      .add('shorebird_patch', patchNumber ?? 0)
      .add('release_label', label)
      .build();

  void report() {
    Measure.instance.trackEvent(name: 'app_release', attributes: attributes);
  }
}
```

We use the patch number in two places:

- **An `app_release` event at startup.** It puts the patch number on every session. Errors and crashes belong to their session, so filtering sessions by `shorebird_patch` tells you which patch an error happened on.
- **Every span.** A small helper starts all our spans with the patch attributes, so one trace can be compared across patches:

  ```dart
  Span startSpan(String name, {Span? parent}) {
    final span = Measure.instance.startSpan(name);
    if (parent != null) span.setParent(parent);
    span.setAttributes(ReleaseInfo.current.attributes);
    return span;
  }
  ```

Measure's docs list symbolication for Shorebird patches as [coming soon](https://measure.sh/docs/error-monitoring/over-the-air-updates#flutter). Until then, if you build with `--obfuscate`, stack traces from patched code may not be readable. This demo builds without obfuscation.

### Trace checkout

Checkout is where the money is, so it gets a trace. `checkout.load` covers everything the customer waits for, from opening the screen to seeing a price and slots:

```dart
Future<void> _load() async {
  final span = startSpan('checkout.load')
    ..setAttributeInt('cart_items', _cart.itemCount)
    ..setAttributeString('restaurant_id', _cart.restaurant!.id);
  try {
    final quote = await _state.api.quote(_cart, parent: span);
    span.setCheckpoint('quote_ready');
    final capacity = await _state.api.capacity(_cart.restaurant!.id, parent: span);
    span.setCheckpoint('capacity_ready');
    if (!mounted) return;
    setState(() { _quote = quote; _capacity = capacity; });
    span.setStatus(SpanStatus.ok);
  } catch (error, stack) {
    span.setStatus(SpanStatus.error);
    Measure.instance.trackError(error, stack, attributes: ReleaseInfo.current.attributes);
  } finally {
    // End after the frame that shows the result: that's when the customer sees it.
    WidgetsBinding.instance.addPostFrameCallback((_) => span.end());
  }
}
```

Each API call made inside the trace gets its own child span (`checkout.quote`, `checkout.capacity`) and sends a `traceparent` header. Each line in the backend log then links back to a span in Measure.

Placing the order is traced too. `order.place` records whether the slot is after midnight and how the customer pays, and a successful order sends an `order_placed` event:

```dart
final span = startSpan('order.place')
  ..setAttributeBool('slot_after_midnight', isAfterMidnight(slot, now))
  ..setAttributeInt('cart_items', _cart.itemCount)
  ..setAttributeString('payment_method', _state.paymentMethod.wireName);
```

The order request carries an `Idempotency-Key` that is created once per checkout screen, so a retry after a timeout can't create a second order.

### Business events

A few custom events make the funnel visible in every session: `cart_item_added` when an item goes into the cart, `checkout_started` when checkout opens, and `order_placed` with the total, the payment method and `slot_after_midnight`. Each event carries `shorebird_patch`, so you can compare the funnel between patches.

### Track HTTP requests

Measure tracks Dio through the `measure_dio` interceptor. Rush uses the `http` package, so it reports requests itself with a 30-line client in `lib/telemetry/measured_http_client.dart`:

```dart
final startTime = measure.getCurrentTime();
final response = await _inner.send(request);
measure.trackHttpEvent(
  url: request.url.toString(),
  method: HttpMethod.fromString(request.method),
  startTime: startTime,
  endTime: measure.getCurrentTime(),
  statusCode: response.statusCode,
  client: 'package:http',
);
```

### Mask the address

The delivery address is personal data. Measure's Flutter SDK masks `Text` widgets according to the mask level you set in the dashboard. Checkout, order tracking and the account screen wrap the address and phone number in `MsrMask`, so they stay hidden at every level:

```dart
MsrMask(child: Text('${address.line1}\n${address.line2}'))
```

### Let customers report problems

On New Year's Eve, support gets messages like "the app is stuck". Measure's bug report screen attaches the session timeline and a screenshot to the report, which is far more useful than a support chat. Rush opens it in two places:

- **Shake the phone anywhere.** `Measure.instance.setShakeListener` opens the report.
- **Tap Help on the order screen.** The report also carries the `order_id`.

```dart
Measure.instance.createBugReportWidget(
  attributes: {
    ...ReleaseInfo.current.attributes,
    'order_id': StringAttr(orderId),
  },
)
```

## Shipping the release with Shorebird

Shorebird replaces `flutter build` for releases. After `shorebird init`:

```bash
git checkout release-1.0.0
shorebird release android -- --dart-define=RUSH_NOW=2026-12-31T22:30:00
```

In a real app you'd leave `RUSH_NOW` out. Here it lets us replay the evening, and every patch must be built with the same flags as the release.

## 22:15: checkout stops working

Open Rush at 22:30, pick Firecracker Momos, add chicken momos and veg momos, and tap **View cart**. The spinner runs for nearly four seconds, and then the whole checkout screen turns grey. There's no app bar and no **Place order** button. The app is still running, and the system back gesture gets the customer out, but there's no way to pay.

![Checkout at 22:30: release 1.0.0 on the left, patch 1 on the right](screenshots/checkout-1.0.0-vs-patch-1.png)

A release build of Flutter does this when a widget throws during `build`: it draws a grey box in place of the widget, and the app carries on. Nothing reaches the OS crash reporter, and your crash-free rate doesn't move. Measure hooks into `FlutterError.onError`, so it records the exception as an **unhandled error**, and a new group appears on the errors list:

```
Bad state: No element
  Iterable.firstWhere
  defaultSlot            lib/logic/delivery_slots.dart
  _CheckoutScreenState.build        lib/screens/checkout_screen.dart
```

![The StateError error group in Measure](screenshots/01-error-group.png)

<!-- TODO: screenshot of the error group and its stack trace -->

### Read the session

Open one of the affected sessions. The timeline shows exactly what the customer did:

1. The `app_release` event: `shorebird_patch: 0`, the base release.
2. Screen views: Restaurant, then Checkout.
3. Taps on the **ADD** buttons, each followed by a `cart_item_added` event.
4. `checkout_started`, then `POST /quote` (about 2.3 seconds), then `GET /restaurants/firecracker-momos/capacity` (about 1.4 seconds).
5. The unhandled `StateError`. After it the customer goes back, opens checkout again, gets the same error, and leaves. There is no `order_placed` event.

![Session timeline leading to the error](screenshots/02-session-timeline.png)

<!-- TODO: screenshot of the session timeline -->

In this scenario, every affected session falls between 22:15 and midnight, and almost all of them are at restaurants that close after midnight.

### The bug

Here is the code that picks the delivery slot checkout selects by default:

```dart
/// We default to the earliest slot tonight; customers ordering in the evening
/// almost always want food tonight.
DeliverySlot defaultSlot(List<DeliverySlot> slots, DateTime now) {
  return slots.firstWhere((slot) => _sameDay(slot.start, now));
}
```

`firstWhere` with no `orElse` throws when nothing matches. Nothing matches when every remaining slot starts after midnight.

On a normal night that needs an order after about 23:15, and few people order that late on a Tuesday. On New Year's Eve, the first two slots are booked out by riders. Checkout skips them, and the window opens at 22:15, during the busiest hour of the year.

The release had a test for `defaultSlot`, but it ran at 20:10.

## Patch 1: fix the error

The fix is three lines. Pick the earliest slot, whatever day it falls on, and handle "no slots" explicitly:

```dart
DeliverySlot? defaultSlot(List<DeliverySlot> slots, DateTime now) {
  return slots.isEmpty ? null : slots.first;
}
```

Slots after midnight are now selected by default and labelled "(after midnight)". When riders are booked for every remaining slot, checkout says "No delivery slots left tonight" instead of turning grey. The test that was missing:

```dart
// The New Year's Eve bug: at 23:42 the only slot starts after midnight.
test('picks a slot after midnight when none is left tonight', () {
  final now = DateTime(2026, 12, 31, 23, 42);
  final slots = deliverySlots(restaurant: biryani, now: now);
  expect(defaultSlot(slots, now)?.start, DateTime(2027, 1, 1, 0, 30));
});
```

Ship it as a patch:

```bash
git checkout patch-1
flutter test
shorebird patch android -- --dart-define=RUSH_NOW=2026-12-31T22:30:00
```

Devices download the patch in the background on their next launch and run it on the launch after that.

### Check that it worked

The patch number is on every session, so you don't have to guess how many devices picked it up. Filter the sessions list by `shorebird_patch`:

- **`shorebird_patch = 0`:** Devices still on the base release. The error continues here until those devices restart twice.
- **`shorebird_patch = 1`:** Devices on the fix. There should be no `StateError`, and there should be `order_placed` events with `slot_after_midnight: true`. Those are customers who couldn't have ordered an hour earlier.

![Sessions filtered by shorebird_patch](screenshots/03-sessions-by-patch.png)

<!-- TODO: screenshot of sessions filtered by shorebird_patch = 1 -->

## Patch 2: the slow checkout

With the error gone, look at the `checkout.load` trace. It shows something that was in the broken sessions all along: `checkout.quote` and `checkout.capacity` run one after the other.

![checkout.load with the two child spans back to back](screenshots/04-checkout-trace-sequential.png)

<!-- TODO: screenshot of a checkout.load trace on patch 1 -->

The two requests don't depend on each other, but the customer waits for the sum of both: about 3.7 seconds under New Year's load. Patch 2 starts them together:

```dart
final quoteRequest = _state.api.quote(_cart, parent: span);
final capacityRequest = _state.api.capacity(_cart.restaurant!.id, parent: span);
// Future.wait listens to both, so a failure in one is never unhandled,
// and rethrows the first error as is.
await Future.wait([quoteRequest, capacityRequest]);
final quote = await quoteRequest;
final capacity = await capacityRequest;
span.setCheckpoint('data_ready');
```

A detail that's easy to get wrong: if you start two futures and `await` them one at a time, an error from the second future while you're awaiting the first is an unhandled async error. In Measure that shows up as an unhandled exception. `Future.wait` listens to both futures from the start.

```bash
git checkout patch-2
shorebird patch android -- --dart-define=RUSH_NOW=2026-12-31T22:30:00
```

Compare `checkout.load` spans with `shorebird_patch = 1` and `shorebird_patch = 2`. The child spans now overlap, and the checkout loads in about 2.3 seconds, the time of the slower request. The `quote_ready` and `capacity_ready` checkpoints have become a single `data_ready`.

![checkout.load on patch 2, child spans in parallel](screenshots/05-checkout-trace-parallel.png)

<!-- TODO: screenshot comparing checkout.load durations on patch 1 and patch 2 -->

The quote endpoint is now the slowest part of checkout. That's a backend problem. The `traceparent` header on `checkout.quote` points the backend team at the exact requests to look at.

## What to take away

- **Code push changes what "version" means.** Measure reports the app version and build, and a Shorebird patch changes neither. Put the patch number on your sessions and spans yourself, or you'll be comparing a mix of patched and unpatched devices.
- **Time-dependent bugs hide in tests and appear on your busiest night.** Tests that pin the clock to the edges help: 23:59, 00:01, and the last slot before closing. Making time injectable (`AppClock` here) is what makes those tests possible.
- **"No crashes" doesn't mean "working".** The checkout was broken without a single crash. Unhandled errors and the screens they happen on are what you need to watch on a big night.
- **Trace the screens that make money.** The error got us into the session, and the `checkout.load` trace showed the slow requests that were there all along.

**Get started:** [Measure Flutter SDK](https://measure.sh/docs/getting-started/flutter) · [Performance tracing](https://measure.sh/docs/performance-tracing) · [Shorebird code push](https://docs.shorebird.dev)
