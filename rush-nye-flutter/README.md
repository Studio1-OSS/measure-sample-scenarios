# Rush: hotfixing a Flutter app on New Year's Eve with Shorebird and Measure

A food delivery app instrumented with [Measure](https://measure.sh) and shipped with [Shorebird](https://shorebird.dev) code push. It goes with the article draft in [ARTICLE.md](ARTICLE.md).

On New Year's Eve, version 1.0.0 breaks checkout from about 22:15: the screen turns grey, but nothing crashes. The two Shorebird patches fix it and then make checkout faster, and Measure shows each step: the error, the session that led to it, which devices have the patch, and the slow requests in the checkout trace.

![Rush: home, menu, checkout and order tracking](screenshots/app-tour.png)

| Tag | What it is |
| --- | --- |
| `rush/release-1.0.0` | Store release. Checkout turns grey late at night. |
| `rush/patch-1` | Shorebird patch: fixes checkout. |
| `rush/patch-2` | Shorebird patch: checkout loads in about half the time. |

## What's in the app

- Restaurants near you, with filters, offers and a countdown to midnight.
- Search across restaurants and dishes.
- Menus by category, with veg markers and a veg-only switch.
- A one-restaurant cart.
- Checkout with address, delivery slot, rider tip, payment method and the bill.
- Live order tracking with the rider.
- Past orders and an account screen.

What Measure records:

| | |
| --- | --- |
| Traces | `checkout.load` (child spans `checkout.quote`, `checkout.capacity`) and `order.place` (child span `order.submit`). Requests send a `traceparent` header to the backend. |
| Events | `app_release`, `cart_item_added`, `checkout_started`, `order_placed`. Each carries the Shorebird patch number. |
| HTTP | Every request, through `MeasuredHttpClient`. |
| Screens | Route names through `MsrNavigatorObserver`, and tab switches through `trackScreenViewEvent`. |
| Privacy | The address, name and phone number are wrapped in `MsrMask`. |
| Bug reports | Shake the phone, or tap **Help** on an order. |

## Run it

You need Flutter 3.41+, Node 18+ and, for the patching steps, the [Shorebird CLI](https://docs.shorebird.dev). Run everything from this folder:

```bash
cd rush-nye-flutter
```

1. Start the mock backend. It defaults to New Year's Eve load:

   ```bash
   node server/rush_server.mjs
   ```

2. Add your Measure credentials. Create one app per platform in the Measure dashboard.
   - Android: add `MEASURE_API_KEY` and `MEASURE_API_URL` to `~/.gradle/gradle.properties`.
   - iOS: `cp ios/Flutter/Measure.xcconfig.example ios/Flutter/Measure.xcconfig` and fill it in.

3. Run the app with the clock set to New Year's Eve:

   ```bash
   flutter run --dart-define=RUSH_NOW=2026-12-31T22:30:00
   ```

4. To see the bug, run `git checkout rush/release-1.0.0`, open Firecracker Momos, add something and tap **View cart**.

The Android emulator reaches the backend on `10.0.2.2`. For a physical device, add `--dart-define=RUSH_API=http://<your-lan-ip>:8787`.

## Layout

- `lib/screens/`: Shell (tabs), home, search, restaurant, checkout, order tracking, orders, account.
- `lib/logic/delivery_slots.dart`: slot logic, and the bug.
- `lib/screens/checkout_screen.dart`: the `checkout.load` and `order.place` traces.
- `lib/telemetry/`: Shorebird patch tagging, span helper, bug reports, and an `http` client that reports to Measure.
- `lib/app_clock.dart`: the injectable clock behind `RUSH_NOW`.
- `server/rush_server.mjs`: the mock API. Use `SURGE=0` for a normal night.
- `test/`: delivery slot and cart tests.

The screenshots were taken from a Linux desktop build of the app.
