# Settle: monitoring a fintech app with Measure, without collecting personal data

A SwiftUI app for paying a credit card bill over netbanking, monitored with [Measure](https://measure.sh) in a way a DPDP review can sign off. It goes with the article draft in [ARTICLE.md](ARTICLE.md).

Settle collects nothing personal: no names, phone numbers, amounts, card details or typed text. It asks the customer before Measure starts, stops the moment they say no, and has a privacy audit that fails the build if personal data would reach Measure. And the telemetry that's left was still enough to find a bug that charged customers twice.

| Tag | What it is |
| --- | --- |
| `settle/v2.4.0` | Tells some customers a successful payment failed, and Try again charges them twice. |
| `settle/v2.4.1` | The fix. |
| `settle/v2.5.0` | The privacy layer: consent, the telemetry policy, PII detection, errors as categories and the privacy audit. |

## What's in the app

- **Home:** the card and available limit, the statement with total and minimum due and a due-date countdown, reward points and recent spends. Banners show a payment in progress or an overpayment.
- **Pay:** total due, minimum due or another amount, a choice of four banks, progress through the bank, and a shareable receipt.
- **Activity:** bill payments with their status, and card spends.
- **Profile:** customer and card details, **Privacy & diagnostics**, **Report a problem**, and the app version.
- **A consent notice** at first launch: why Settle collects diagnostics, what it shares and what it never shares.

## How it keeps personal data out of Measure

| | |
| --- | --- |
| Consent | Measure is initialized with `autoStart: false` and started only after the customer agrees. Turning it off calls `Measure.stop()` and `Measure.clearUserId()`. (`Settle/Diagnostics.swift`) |
| Measure config | No request or response bodies, auth and session headers blocked, all text and media masked in screenshots, no system log collection, and log ignore patterns for personal data. (`Settle/SettleApp.swift`) |
| Telemetry policy | Every span, event, screen and log message Settle may send, by name, and a rule for every attribute's value. Anything else is dropped and reported. (`SettleKit/.../Privacy/TelemetryPolicy.swift`) |
| PII detection | PAN, card numbers (Luhn), Aadhaar (Verhoeff), Indian mobile numbers, email and UPI IDs. Every value is scanned before it's sent. (`PIIDetector.swift`) |
| Errors | Sent as a category, status code and gateway error code. The gateway's messages, which name the customer, stay on the phone. |
| Taps | `msrMask()` on tappable views that show amounts, because Measure keeps a tapped view's first line of text unless it's masked. |
| CI | Every payment test ends with a privacy audit; one runs a whole payment against the gateway; a coverage test checks that every telemetry name in the code is in the policy. |

What Measure still records, all on the allowlist: `checkout.pay` with `payment.create`, `payment.bank_handoff` and `payment.confirm`; `home.load` with four child spans; `payment_result_shown` (what the customer was told next to what the gateway knew) and `excess_payment_seen`; screen views; crashes, hangs, launches and HTTP timings.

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

   `Config/Settle.xcconfig` also sets the data region and retention shown on the Privacy screen. Match them to your Measure server.

3. Generate the project and run the `Settle` scheme on a simulator:

   ```bash
   xcodegen && open Settle.xcodeproj
   ```

4. To see the double charge, run `git checkout settle/v2.4.0`, pay the bill, approve at the bank, and tap **Try again** when the app says the payment failed.

`curl -X POST localhost:4242/reset` starts the demo again. `curl localhost:4242/ledger` lists duplicate charges.

On a physical device, set `SETTLE_GATEWAY_URL` in `Config/Settle.xcconfig` to your Mac's LAN address.

## Tests

SettleKit holds the payment flow and the whole privacy layer, with no UIKit or Measure dependency, so its tests run on macOS or Linux. With the gateway running, the integration tests and the end-to-end privacy audit run against it too:

```bash
SETTLE_GATEWAY_URL=http://localhost:4242 swift test --package-path SettleKit
```

## Layout

- `Settle/`: the app. `Diagnostics.swift` starts and stops Measure, `MeasureTelemetry.swift` is the only code that sends app data to the SDK, and `Views/PrivacyView.swift` has the consent notice and the Privacy screen.
- `SettleKit/Sources/SettleKit/PaymentFlow.swift`: the payment flow and its tracing.
- `SettleKit/Sources/SettleKit/Privacy/`: the telemetry policy, `PrivateTelemetry`, `PIIDetector` and consent.
- `server/gateway.mjs`: the mock account, gateway and bank pages.
