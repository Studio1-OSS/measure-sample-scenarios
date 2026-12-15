---
title: "\"Payment failed.\" It didn't. Debugging an iOS netbanking flow with Measure.sh"
published: false
description: A credit card app tells customers a successful payment failed, and they pay twice. We find out why with Measure.sh traces and events, fix it, and prove the fix.
tags: ios, swift, fintech, observability
cover_image:
---

<!--
DRAFT. Before publishing:
- Run the app on a simulator with your Measure keys and replace each "TODO: screenshot" with a real capture from the dashboard.
- DEV needs uploaded images: replace the relative screenshot paths with the URLs DEV gives you.
- Timings below come from the mock gateway in this repo (server/gateway.mjs), which settles payments 7 seconds after approval. Re-check them against your own Measure traces.
-->

Every payments team knows this support ticket: *"Your app said my payment failed, so I paid again. Now I've been charged twice."*

Nothing crashed. The API returned 200s. The bank settled both payments correctly. And yet the app told the customer something that wasn't true, and the customer acted on it.

I built Settle, a SwiftUI app for paying a credit card bill over netbanking, to show how that happens and how to catch it. The app is monitored with [Measure.sh](https://measure.sh). Every payment is one trace, from the Pay tap to the bank and back. Every result the app shows is recorded next to what the gateway actually said.

All the code is in this repository. `settle/v2.4.0` is the release with the bug, and `settle/v2.4.1` is the fix.

## TL;DR

- **The app asked too early.** 2.4.0 checked the payment once, right after the bank's redirect. The gateway correctly said `processing`, and the app showed "Payment failed". In the demo, that check took 1 ms. The bank needed 7 seconds.
- **Try again charged the customer twice.** Each retry made a new idempotency key, so the gateway created a second payment. Both settled: ₹36,900 paid on an ₹18,450 bill.
- **One event made it obvious.** `payment_result_shown` records what the customer was told next to what the gateway last said. `result: failed` with `server_status: processing` is the bug, in one filter.
- **2.4.1 polls, remembers and never pays twice.** The confirmer polls for up to 45 seconds (11 s and 5 polls in the demo). The payment in progress is saved to disk, so it survives iOS ending the app. And tapping Pay on a payment that reached the bank checks it instead of paying again.

## Built with SwiftUI and Measure.sh

| Part | What it does in Settle |
| --- | --- |
| SwiftUI, iOS 16+ | Home, a pay sheet with receipts, Activity and Profile |
| Measure iOS SDK 0.19.1 | Crashes, hangs, launches, `URLSession` requests and session timelines, plus custom spans, events, screen views and bug reports |
| SettleKit | Models, amount rules, due dates, the HTTP client and the payment confirmer, with no UIKit or Measure dependency, tested with `swift test` |
| Node mock gateway | The account, statement, spends, banks, payments and bank pages, with month-end settlement delays |

The app has three tabs. **Home** shows the card and available limit, the statement with a due-date countdown, reward points and recent spends. **Pay** takes the total due, the minimum due or another amount, from one of four banks, and ends with a shareable receipt. **Activity** lists bill payments and card spends. **Profile** has the customer's details and **Report a problem**.

<!-- TODO: screenshot of Home, the pay sheet, the receipt and Activity -->

## Why netbanking is hard to get right

Paying with netbanking means the customer leaves the app:

1. The app creates a payment with the gateway (`POST /payments`).
2. The app opens the bank's page in Safari. The customer approves.
3. The bank redirects to `settle://payment-return?payment_id=…` and iOS brings Settle back.
4. The app asks the gateway for the payment's status and shows the result.

UPI apps, 3-D Secure card checks and most wallet top-ups work the same way.

| Problem | What can go wrong |
| --- | --- |
| The customer is in another app for seconds or minutes | iOS can end your app while they're away |
| The bank approves instantly but settles later | Right after the redirect, the payment is still `processing` |
| A status request can time out | A timeout says nothing about the payment |
| The customer can tap Pay again | Without a stable idempotency key, the gateway makes a second payment |

## How a payment is traced with Measure.sh

Measure collects crashes, hangs, launches, lifecycle events and every `URLSession` request without extra code. Settle adds:

| Span or event | What it records |
| --- | --- |
| `checkout.pay` | One payment, from the Pay tap to the result, with `bank_id`, `amount_choice`, `returned_via` and `result` |
| `payment.create` | Creating the payment with the gateway |
| `payment.bank_handoff` | The time the customer spent at the bank |
| `payment.confirm` | Checking the result, with `polls`, `poll_errors` and `last_server_status` |
| `home.load` | Loading Home, with four parallel child spans |
| `payment_result_shown` | What the app told the customer, next to what the gateway last said |
| `excess_payment_seen` | The customer saw that they paid more than the bill |

```swift
let checkout = Measure.startSpan(name: "checkout.pay")
checkout.setAttribute("method", value: "netbanking")
checkout.setAttribute("bank_id", value: request.bankId)
checkout.setAttribute("amount_choice", value: request.amountChoice.rawValue)

let create = Measure.startSpan(name: "payment.create").setParent(checkout)
let payment = try await gateway.createPayment(
    request,
    idempotencyKey: UUID().uuidString,
    headers: Telemetry.traceHeaders(create)
)
create.setStatus(.ok).end()

checkout.setCheckpoint("bank_opened")
bankSpan = Measure.startSpan(name: "payment.bank_handoff").setParent(checkout)
_ = await UIApplication.shared.open(payment.actionUrl)
```

`Telemetry.traceHeaders` adds a W3C `traceparent` header to each gateway request, so a span in Measure leads straight to the gateway's log line for the same request:

```swift
[Measure.getTraceParentHeaderKey(): Measure.getTraceParentHeaderValue(span: span)]
```

The most useful line of code in the release was this event:

```swift
Measure.trackEvent(name: "payment_result_shown", attributes: [
    "result": .string(shown),                                      // what we told the customer
    "server_status": .string(serverStatus?.rawValue ?? "unknown"), // what the gateway last said
])
```

When those two values disagree, the customer is about to do something wrong.

## What Measure.sh never sees

A payments app handles card numbers, amounts and personal details. Measure is built so that monitoring doesn't copy them.

- **SwiftUI screenshots are masked by default.** Measure attaches a screenshot to crashes and bug reports and masks it on the phone before upload. Settle unmasks static labels so screenshots stay readable, and marks card numbers, amounts and customer details with `.msrMask()` explicitly, so they stay hidden even if the defaults change.

  ```swift
  Text(card.name).font(.headline).msrUnmask()
  Text("••••  ••••  ••••  \(card.last4)").msrMask()
  Text(formatRupees(paise: statement.outstanding)).msrMask()
  ```

- **Request and response bodies aren't collected.** Measure keeps the URL, method, status and timing. Bodies are off unless you opt a URL in with [Adaptive Capture](https://measure.sh/docs/adaptive-capture#http-events). For a payments API, leave them off. Headers like `Authorization` are always blocked.
- **The user ID isn't personal data.** `Measure.setUserId("cust_7f3a91")` is an internal reference. Support can find a customer's sessions with it, and nothing in Measure identifies the person.
- **Attributes are IDs, statuses and counts.** Bank IDs, how the amount was chosen, payment statuses, poll counts. Never the card number.

## The bug report

Check out `settle/v2.4.0` and run the app on a simulator. Tap **Pay bill**, keep **Total due**, choose Unity Bank and approve on the bank page. Settle comes back and says:

> Payment didn't go through. Payment failed. You have not been charged.

Tap **Try again** and approve again. Ten seconds later, Home shows a red banner: *"You paid ₹18,450 more than your bill."* Activity lists two paid payments for the December bill, and the gateway log says:

```
!! duplicate charge on bill bill_2026_12: pay_27b9ddbd, pay_06a47c1c
```

## Finding it in Measure

### The session timeline

Search sessions by the customer's user ID. The timeline puts every event in order:

1. Screen views for Home, then Pay.
2. The Pay tap, and `POST /payments` returns `201`.
3. The app goes to the background (Safari opens), then comes back (the bank's redirect).
4. `GET /payments/pay_27b9ddbd` returns `200` in a few milliseconds.
5. `payment_result_shown` with `result: failed` and `server_status: processing`.
6. **Try again**, and a second `POST /payments` returns `201` with a new payment ID.
7. When Home reloads after both payments settle, `excess_payment_seen`.

<!-- TODO: screenshot of the v2.4.0 session timeline -->

The status request didn't fail or time out. The gateway answered correctly: the payment was `processing`. The app treated "not succeeded yet" as "failed".

### The traces

Open `payment.confirm` and filter to status `error`. In 2.4.0, every one has `last_server_status: processing`. None is a real decline. In the `checkout.pay` trace, `payment.confirm` takes about a millisecond, while the bank needs seconds. The app asks once, too early, and decides.

<!-- TODO: screenshot of payment.confirm spans with last_server_status = processing -->

### The second shape of the bug

Some sessions end right after the app goes to the background. The next session starts with a cold launch, and its first entry is a warning:

```
Ignoring bank return: no payment in progress   payment_id=pay_9c04e1aa
```

<!-- TODO: screenshot of the relaunched session -->

iOS ended Settle while the customer was at the bank. That's common on phones with little free memory, and banking apps are heavy. Settle kept the payment in a property on an object that died with the process, so the relaunched app showed the full amount still due and an active **Pay bill** button.

### Three root causes

All in `PaymentCoordinator.swift` in `settle/v2.4.0`:

1. **One status check decides the outcome.** `processing` is shown as `failed`.
2. **The payment in progress lives only in memory.** A relaunch loses it.
3. **Try again creates a new idempotency key.** The gateway's duplicate protection never gets a chance.

The third one turns a confusing message into a double charge.

## The fix: 2.4.1

**Save the payment before leaving the app.** The payment in progress is written to Application Support before the bank page opens. Home reads it too, so after a relaunch it shows *"Payment of ₹18,450 in progress"* and disables **Pay bill**.

```swift
public struct PendingPayment: Codable, Equatable, Sendable {
    public let request: PaymentRequest  // bill, amount, bank
    public let idempotencyKey: String
    public let startedAt: Int64         // Measure.getCurrentTime() at the Pay tap
    public var paymentId: String?

    public var reachedGateway: Bool { paymentId != nil }
}
```

**Never pay twice for a payment that reached the bank.** Tapping Pay checks it instead:

```swift
if store.load()?.reachedGateway == true {
    await resumePendingPayment(via: "pay_tapped")
    return
}
```

**Keep the idempotency key until there's a final answer,** so a retry after a timeout gets the original payment back.

**Poll, and make "processing" its own state.** `PaymentConfirmer` polls with backoff for about 45 seconds. A timeout counts as "don't know", not as a failure. If the bank still hasn't settled, the app says so, with a **Check again** button:

> Unity Bank is still confirming your payment. Please don't pay again.

**Keep the trace whole across a relaunch.** The relaunched app restarts `checkout.pay` from the saved tap time, so the trace shows the customer's full wait. Measure's clock is protected from device clock changes, so the backdated span lines up with the rest of the session.

```swift
checkout = Measure.startSpan(name: "checkout.pay", timestamp: pending.startedAt)
checkout.setAttribute("resumed_from_saved_payment", value: true)
```

What 2.4.1 does against the mock gateway:

| Scenario | 2.4.0 | 2.4.1 |
| --- | --- | --- |
| Pay, bank settles 7 s after approval | "Payment failed" after one check | "Payment successful" after 5 polls, about 11 s |
| Try again after that | Second payment, ₹36,900 charged | Not offered. The payment succeeded |
| iOS ends the app at the bank | Bill shown as unpaid, Pay enabled | "Payment in progress" banner after relaunch |
| Pay tapped again after relaunch | New payment | Checks the existing payment. Total paid: ₹18,450 |

`PaymentConfirmer` and `PendingPaymentStore` live in SettleKit, so their tests run with `swift test` on macOS or Linux. One of them reproduces the bug against the gateway: a single check right after the redirect sees `processing`, and the confirmer sees `succeeded`.

```bash
SETTLE_GATEWAY_URL=http://localhost:4242 swift test --package-path settle-payments-ios/SettleKit
```

## Proving the fix in production

Filter by app version and compare 2.4.0 with 2.4.1:

- **`payment_result_shown` with `result: failed` and `server_status: processing`** should drop to zero. That combination is the bug.
- **`excess_payment_seen`** should stop for new payments. The ones still arriving are customers double-charged on 2.4.0, and support can reach them before they write in.
- **`result: still_processing`** shows how often a bank takes longer than 45 seconds. If it's common, send a push notification when the payment settles.
- **`polls` on `payment.confirm`, split by `bank_id`,** shows which bank is slow, and gives you the data to tune the polling delays.

<!-- TODO: screenshot comparing payment_result_shown on 2.4.0 and 2.4.1 -->

## What this demo can't tell you

- **Real bank timings.** The mock gateway always settles in 7 seconds. Real banks vary by bank, by time of day and most of all at month end.
- **How often iOS ends the app.** That depends on the phone and on how heavy the bank's page or app is. `checkout.pay` spans with `resumed_from_saved_payment` will tell you on real devices.
- **Refunds.** Settle shows an overpayment and lets the customer contact support. Paying the money back is a backend process this demo doesn't model.

## What to take away

The worst payment bugs don't crash. The app gives a confident, wrong answer, and the customer acts on it. Crash reporting can't see that. You need:

- a trace that covers the whole payment, including the part where your app isn't running;
- an event recording what you told the customer, next to what the server knew;
- an event for the damage, like a double payment, so you see it before support does;
- a `traceparent` header, so the app's view and the backend's view meet on one request.

Measure.sh is open source and you can host it yourself. Start with the [iOS SDK docs](https://measure.sh/docs/getting-started/ios) or the [GitHub repo](https://github.com/measure-sh/measure). The code for this post is in [measure-samples](https://github.com/shivaylamba/measure-samples/tree/main/settle-payments-ios).
