# Settle: monitoring a netbanking payment flow on iOS with Measure

A SwiftUI app for paying a credit card bill, instrumented with [Measure](https://measure.sh). The customer leaves the app to approve the payment at their bank and comes back. It goes with the article draft in [ARTICLE.md](ARTICLE.md).

In version 2.4.0, the app checks the payment once, right after the bank's redirect. The bank hasn't settled yet, so the app says "Payment failed", and **Try again** charges the customer a second time. Version 2.4.1 fixes it. Measure shows each step: the session, the `payment.confirm` spans, and an event that records what the customer was told next to what the gateway knew.

| Tag | What it is |
| --- | --- |
| `settle/v2.4.0` | Shipped release. Tells some customers a successful payment failed, and Try again charges them twice. |
| `settle/v2.4.1` | The fix. |

## What's in the app

- **Home:** the card and available limit, the statement with total and minimum due and a due-date countdown, reward points, recent spends. Banners show a payment in progress or an overpayment.
- **Pay:** total due, minimum due or another amount (validated), a choice of four banks, progress through the bank, and a shareable receipt.
- **Activity:** bill payments with their status, and card spends.
- **Profile:** customer and card details, **Report a problem**, and the app version.

What Measure records:

| | |
| --- | --- |
| Traces | `checkout.pay`, with child spans `payment.create`, `payment.bank_handoff` and `payment.confirm`. `home.load`, with four parallel child spans. Every gateway request sends a `traceparent` header. |
| Events | `payment_result_shown` (what the customer saw next to what the gateway said) and `excess_payment_seen`. |
| Screens | `trackScreenView` for tabs, the pay sheet and the receipt. |
| User | `setUserId` with an internal customer reference, not personal data. |
| Bug reports | Shake the phone, **Profile → Report a problem**, or **Contact support** on the overpayment banner. |
| Privacy | Card numbers, amounts and customer details use `msrMask()`. Static labels use `msrUnmask()`. |

## Run it

You need Xcode 15+, Node 18+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run everything from this folder:

```bash
cd settle-payments-ios
```

1. Start the mock gateway. The bank takes 7 seconds to settle, like it can at month end:

   ```bash
   node server/gateway.mjs
   ```

2. Create an iOS app in your Measure dashboard and copy its API key and URL:

   ```bash
   cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
   ```

3. Generate the project and run the `Settle` scheme on a simulator:

   ```bash
   xcodegen && open Settle.xcodeproj
   ```

4. To see the bug, run `git checkout settle/v2.4.0`, pay the bill, approve at the bank, and tap **Try again** when the app says the payment failed.

`curl -X POST localhost:4242/reset` starts the demo again. `curl localhost:4242/ledger` lists duplicate charges.

On a physical device, set `SETTLE_GATEWAY_URL` in `Config/Settle.xcconfig` to your Mac's LAN address.

## Tests

`SettleKit` has no UIKit or Measure dependency, so its tests run on macOS or Linux. With the gateway running, the integration tests run against it too:

```bash
SETTLE_GATEWAY_URL=http://localhost:4242 swift test --package-path SettleKit
```

## Layout

- `Settle/PaymentCoordinator.swift`: the payment flow and its traces and events.
- `Settle/AppModel.swift`: loads Home, traced as `home.load`.
- `Settle/Telemetry.swift`: screen views, `traceparent` headers and bug reports.
- `Settle/Views/`: Home, the pay sheet and receipt, Activity, Profile.
- `SettleKit/`: models, amount rules, due dates, the HTTP client, and (in 2.4.1) `PaymentConfirmer` and `PendingPaymentStore`.
- `server/gateway.mjs`: the mock account, gateway and bank pages.
