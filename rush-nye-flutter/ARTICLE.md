---
title: Hotfixing a Flutter app on New Year's Eve with Shorebird and Measure.sh
published: false
description: A food delivery app breaks checkout at 22:15 on the busiest night of the year. We find it with Measure.sh and ship the fix as a Shorebird code push patch, without waiting for app review.
tags: flutter, mobile, observability, performance
cover_image:
---

<!--
DRAFT. Before publishing:
- Run the app on a device with your Measure keys and replace each "TODO: screenshot" with a real capture from the dashboard.
- DEV needs uploaded images: replace the relative screenshot paths with the URLs DEV gives you.
- Timings below come from the mock backend in this repo (server/rush_server.mjs). Re-check them against your own Measure traces.
-->

New Year's Eve is the busiest night of the year for food delivery, and the order peak lands in the last two hours before midnight. If checkout breaks at 22:30, you can't wait two days for App Store review. By then the night is over.

The bug in this story doesn't even crash the app. The crash-free rate stays at 100% while nobody can pay.

I built Rush, a Flutter food delivery app, to show how that night plays out. Checkout breaks at 22:15. We find the cause with [Measure.sh](https://measure.sh), ship the fix as a [Shorebird](https://shorebird.dev) code push patch, and use Measure to prove the patch worked. Then the same trace shows a slow checkout, and a second patch makes it faster.

All the code is in this repository. `rush/release-1.0.0` is the store release, and `rush/patch-1` and `rush/patch-2` are the two Shorebird patches.

## TL;DR

- **Broken, but not crashed.** A `firstWhere` with no match throws inside `build`. A release build of Flutter draws a grey screen and carries on, so Measure records an **unhandled error**, not a crash. On New Year's Eve it starts at about 22:15.
- **Code push changes what "version" means.** A Shorebird patch doesn't change the app version or build number. Rush puts the patch number on every session, span and event, so Measure can split "before" and "after" a patch.
- **The fix shipped in minutes.** Patch 1 is three lines plus the test that was missing. Customers get it the next time they restart the app, with no store review.
- **The trace found a second problem.** The `checkout.load` span showed two independent requests running one after the other: about 3.7 s against the mock backend's New Year's Eve load. Patch 2 runs them together, so checkout waits only for the slower one, about 2.3 s.

## Built with Flutter, Shorebird and Measure.sh

| Part | What it does in Rush |
| --- | --- |
| Flutter 3.41+ | The app: restaurants, search, menus, cart, checkout, order tracking, order history, account |
| Shorebird | Store releases and code push patches |
| `measure_flutter` 0.10.1 | Errors, crashes, HTTP, screen views, session timelines, plus custom spans and events |
| `shorebird_code_push` | Reads the current patch number on the device |
| Node mock backend | Restaurants, quotes, rider capacity and orders, with a New Year's Eve "surge" mode |

![Rush: home, menu, checkout and order tracking](screenshots/app-tour.png)

## What makes New Year's Eve hard

| Problem | How the app handles it |
| --- | --- |
| Orders peak in the two hours before midnight | Delivery slots run past midnight at restaurants that stay open late |
| Riders are fully booked | Checkout skips the slots that have no rider left |
| Prices change with demand | Checkout asks the backend for a surge quote before showing a price |
| A broken release can't wait for app review | Releases go out through Shorebird, so a fix ships as a patch |
| The bug depends on the time of day | The app reads time from an injectable `AppClock`, so the evening can be replayed at any hour |

```bash
node server/rush_server.mjs            # New Year's Eve load
flutter run --dart-define=RUSH_NOW=2026-12-31T22:30:00
```

## How Rush is traced with Measure.sh

Measure collects errors, crashes, HTTP requests and session timelines without extra code. Rush adds spans and events for the parts of the app that make money:

| Span or event | What it records |
| --- | --- |
| `checkout.load` | From opening checkout to seeing a price and delivery slots |
| `checkout.quote`, `checkout.capacity` | The two backend requests inside `checkout.load` |
| `order.place`, `order.submit` | Placing the order, with `slot_after_midnight` and `payment_method` |
| `app_release` | The Shorebird patch number, once per launch |
| `cart_item_added`, `checkout_started`, `order_placed` | The order funnel |

Every span and event carries `shorebird_patch`. Requests made inside a span send a `traceparent` header, so a backend log line can be matched to its span in Measure.

### Tag everything with the Shorebird patch number

A Shorebird patch doesn't change the app's version name or build number. In Measure, devices on the 1.0.0 release, patch 1 and patch 2 all report `1.0.0 (1)`. To compare before and after a patch, the app records the patch number itself. `shorebird_code_push` reads it from the local updater, with no network call:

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

A small helper starts every span with those attributes:

```dart
Span startSpan(String name, {Span? parent}) {
  final span = Measure.instance.startSpan(name);
  if (parent != null) span.setParent(parent);
  span.setAttributes(ReleaseInfo.current.attributes);
  return span;
}
```

Measure's docs list symbolication for Shorebird patches as [coming soon](https://measure.sh/docs/error-monitoring/over-the-air-updates#flutter). Until then, if you build with `--obfuscate`, stack traces from patched code may not be readable. Rush builds without obfuscation.

### Trace checkout

`checkout.load` covers everything the customer waits for. It ends after the frame that shows the result, because that's when the customer sees it:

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
    WidgetsBinding.instance.addPostFrameCallback((_) => span.end());
  }
}
```

Rush uses the `http` package, so a 30-line client in `lib/telemetry/measured_http_client.dart` reports each request with `Measure.instance.trackHttpEvent`.

## What Measure.sh never sees

A delivery app knows where its customers live. Monitoring shouldn't copy that anywhere.

- **Addresses, names and phone numbers are masked on the phone.** Checkout, order tracking and the account screen wrap them in `MsrMask`, so they stay hidden in screenshots whatever mask level the dashboard sets.

  ```dart
  MsrMask(child: Text('${address.line1}\n${address.line2}'))
  ```

- **Request and response bodies aren't collected.** Measure keeps the URL, method, status and timing. Bodies are off by default, and sensitive headers such as `Authorization` are always blocked.
- **Attributes are IDs and numbers.** Restaurant IDs, item counts, totals, the payment method and the patch number. No addresses, no free text.
- **Bug reports are opt-in.** Customers shake the phone or tap **Help** on an order to open Measure's bug report screen. The report carries the session timeline, a masked screenshot, the patch number and the order ID.

## 22:15: checkout stops working

Open Rush at 22:30, pick Firecracker Momos, add two plates and tap **View cart**. The spinner runs for nearly four seconds, and then the whole checkout screen turns grey. There's no app bar and no **Place order** button. The back gesture still works, but there's no way to pay.

![Checkout at 22:30: release 1.0.0 on the left, patch 1 on the right](screenshots/checkout-1.0.0-vs-patch-1.png)

A release build of Flutter does this when a widget throws during `build`. It draws a grey box in place of the widget and keeps running. Nothing reaches the OS crash reporter, and the crash-free rate doesn't move. Measure hooks into `FlutterError.onError`, so it records the exception as an **unhandled error**, and a new group appears on the errors list:

```
Bad state: No element
  Iterable.firstWhere
  defaultSlot                   lib/logic/delivery_slots.dart
  _CheckoutScreenState.build    lib/screens/checkout_screen.dart
```

<!-- TODO: screenshot of the error group and its stack trace in Measure -->

### What the session showed

The session timeline shows what the customer did, in order:

1. `app_release` with `shorebird_patch: 0`, the base release.
2. Screen views: Restaurant, then Checkout.
3. Taps on **ADD**, each followed by `cart_item_added`.
4. `checkout_started`, then `POST /quote` (about 2.3 s), then `GET /restaurants/firecracker-momos/capacity` (about 1.4 s).
5. The unhandled `StateError`. The customer goes back, opens checkout again, gets the same error and leaves. There's no `order_placed`.

<!-- TODO: screenshot of the session timeline -->

### The bug

```dart
/// We default to the earliest slot tonight; customers ordering in the evening
/// almost always want food tonight.
DeliverySlot defaultSlot(List<DeliverySlot> slots, DateTime now) {
  return slots.firstWhere((slot) => _sameDay(slot.start, now));
}
```

`firstWhere` with no `orElse` throws when nothing matches, and nothing matches when every remaining slot starts after midnight. On a normal night that needs an order after about 23:15 at a late-night restaurant. On New Year's Eve the first two slots are booked out, checkout skips them, and the window opens at 22:15, during the busiest hour of the year.

The release had a test for `defaultSlot`. It ran at 20:10.

## Patch 1: fix the error, ship it in minutes

Pick the earliest slot, whatever day it falls on, and handle "no slots" explicitly:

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

```bash
git checkout rush/patch-1
cd rush-nye-flutter && flutter test
shorebird patch android -- --dart-define=RUSH_NOW=2026-12-31T22:30:00
```

Every patch must be built with the same flags as the release. Devices download the patch in the background on their next launch and run it on the launch after that.

### Proving the patch worked

Because the patch number is on every session, there's no guessing how many devices picked it up. Filter sessions by `shorebird_patch`:

- **`shorebird_patch = 0`:** devices still on the base release. The error continues here until they restart twice.
- **`shorebird_patch = 1`:** devices on the fix. No `StateError`, and `order_placed` events with `slot_after_midnight: true`. Those are customers who couldn't have ordered an hour earlier.

<!-- TODO: screenshot of sessions filtered by shorebird_patch = 1 -->

## Patch 2: the trace showed a slow checkout

With the error gone, look at `checkout.load` again. It shows something that was in the broken sessions all along: `checkout.quote` and `checkout.capacity` run one after the other.

<!-- TODO: screenshot of a checkout.load trace on patch 1, child spans back to back -->

The two requests don't depend on each other, but the customer waits for both: about 3.7 s under the mock backend's New Year's Eve load. Patch 2 starts them together:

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

A detail that's easy to get wrong: if you start two futures and `await` them one at a time, an error from the second future while you're awaiting the first is an unhandled async error. In Measure that shows up as a new error group. `Future.wait` listens to both from the start.

Compare `checkout.load` with `shorebird_patch = 1` and `shorebird_patch = 2`. The child spans overlap, and checkout loads in about the time of the slower request, about 2.3 s.

<!-- TODO: screenshot comparing checkout.load on patch 1 and patch 2 -->

The quote endpoint is now the slowest part of checkout. That's a backend problem, and the `traceparent` on `checkout.quote` points the backend team at the exact requests.

## What this demo can't tell you

- **Real traffic.** The timings come from a mock backend that adds New Year's Eve delays on purpose. A real surge quote could be faster or much slower.
- **Patch adoption speed.** How fast devices move to a patch depends on how often people restart the app. Measure shows you the split; it can't speed it up.
- **Obfuscated stack traces.** Until Measure supports symbolication for Shorebird patches, keep obfuscation off or keep your symbol files for each patch.

## What to take away

- **"No crashes" doesn't mean "working".** Checkout was broken without a single crash. Watch unhandled errors and the screens they happen on, especially on a big night.
- **Code push needs its own version label.** Put the patch number on sessions, spans and events, or you'll compare a mix of patched and unpatched devices.
- **Time-dependent bugs hide in tests.** Pin the clock to the edges: 23:59, 00:01, the last slot before closing. An injectable clock makes those tests possible.
- **Trace the screens that make money.** The error got us into the session. The `checkout.load` trace showed the slow requests that were there all along.

Measure.sh is open source and you can host it yourself. Start with the [Flutter SDK docs](https://measure.sh/docs/getting-started/flutter) or the [GitHub repo](https://github.com/measure-sh/measure). The code for this post is in [measure-sample-scenarios](https://github.com/Studio1-OSS/measure-sample-scenarios/tree/main/rush-nye-flutter).
