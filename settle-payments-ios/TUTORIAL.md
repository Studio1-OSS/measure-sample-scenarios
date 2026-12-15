# "Payment failed." It didn't. Debugging a netbanking flow on iOS with Measure

Every payments team knows this support ticket: *"Your app said my payment failed, so I paid again. Now I've been charged twice."*

Nothing crashed. The API returned 200s. The bank settled both payments correctly. And yet the app told the customer something that wasn't true, and the customer acted on it.

This tutorial walks through that bug in Settle, a SwiftUI app for paying a credit card bill. We'll instrument the app with [Measure](https://measure.sh), use the session timeline and traces to work out why it said "failed", fix it, and use the same telemetry to confirm the fix in production.

The code is in this repository. `v2.4.0` is the release with the bug, and `v2.4.1` is the fix.

## The app

Settle has three tabs and a pay sheet:

- **Home:** the card with its available limit, the current statement (total due, minimum due and days until the due date), reward points and recent spends.
- **Pay:** pay the total due, the minimum due or another amount, from one of four netbanking banks. Then follow the payment through the bank and get a receipt you can share.
- **Activity:** bill payments with their status, and card spends on the statement.
- **Profile:** customer and card details, **Report a problem**, and the app version.

Paying the bill uses netbanking, which means the customer leaves the app:

1. The app creates a payment with the gateway (`POST /payments`).
2. The app opens the bank's NetBanking page in Safari. The customer approves.
3. The bank redirects to `settle://payment-return?payment_id=…` and iOS brings Settle back.
4. The app asks the gateway for the payment's status and shows the result.

UPI apps, 3-D Secure card checks and most wallet top-ups work the same way. The step to watch is step 2. For anywhere from a few seconds to a few minutes your app is in the background, and you don't control what happens to it.

The repo includes a mock backend in `server/gateway.mjs`. It serves the account, statement, spends, banks and payment history, plus the bank pages. It behaves like a real gateway at month end: approval is instant, but settlement takes 7 seconds.

```bash
node server/gateway.mjs
curl -X POST localhost:4242/reset   # start the demo again
```

## Instrumenting the app

Measure's iOS SDK already captures crashes, app hangs, launches, lifecycle events and every `URLSession` request without extra code. For a payments app we add:

- one **trace** per payment, and one for loading Home;
- **custom events** recording what the customer was told and what they saw;
- **screen views** for the tabs and sheets;
- a **user ID** that support can search by, without putting personal data in Measure;
- **bug reports** from inside the app;
- **masking** for card and customer details.

### Set up the SDK

Install the SDK with Swift Package Manager. The XcodeGen spec in `project.yml` pins the `ios-v0.19.1` release. Then initialize it as early as possible:

```swift
// SettleApp.swift
Measure.initialize(
    with: ClientInfo(apiKey: info["MeasureApiKey"] as? String ?? "",
                     apiUrl: info["MeasureApiUrl"] as? String ?? ""),
    config: BaseMeasureConfig()
)
Measure.setUserId("cust_7f3a91")
Measure.onShake {
    Telemetry.reportProblem(from: "shake")
}
```

The user ID is an internal customer reference, not an email or phone number. Support can paste it into Measure to find a customer's sessions, and nothing in Measure identifies the person.

### Trace the payment

Every payment gets a `checkout.pay` span, with a child span for each step. The bank and how the customer chose the amount go on as attributes:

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

When the bank redirects back, we end `payment.bank_handoff`, add an `app_returned` checkpoint and start `payment.confirm`.

`Telemetry.traceHeaders` adds a W3C `traceparent` header to each gateway request:

```swift
static func traceHeaders(_ span: any Span) -> [String: String] {
    [Measure.getTraceParentHeaderKey(): Measure.getTraceParentHeaderValue(span: span)]
}
```

The mock gateway logs that header on every request. In a real backend, your tracing middleware picks it up, so a span in Measure leads straight to the server-side log lines for the same request. See [distributed tracing](https://measure.sh/docs/api-reference#distributed-tracing).

### Trace Home

Home needs four requests: the account, spends, payment history and banks. None depends on another, so they run in parallel under one `home.load` span:

```swift
let span = Measure.startSpan(name: "home.load")
// ... one child span per request: account.fetch, transactions.fetch, payments.fetch, banks.fetch
async let account = Self.traced(accountSpan) { try await service.account(headers: accountHeaders) }
async let transactions = Self.traced(spendsSpan) { try await service.transactions(headers: spendsHeaders) }
async let payments = Self.traced(paymentsSpan) { try await service.payments(headers: paymentsHeaders) }
async let banks = Self.traced(banksSpan) { try await service.banks(headers: banksHeaders) }
let loaded = try await (account, transactions, payments, banks)
```

### Record what the customer saw

This event was the most useful line of code in the release:

```swift
Measure.trackEvent(name: "payment_result_shown", attributes: [
    "result": .string(shown),                                      // what we told the customer
    "server_status": .string(serverStatus?.rawValue ?? "unknown"), // what the gateway last said
])
```

It records what the customer was told next to what the gateway last said. When those two values disagree, the customer is about to do something wrong.

A second event records the consequence. The gateway reports any amount paid beyond the bill, and Home shows a red banner when there is some: *"You paid ₹18,450 more than your bill."* The first time a session shows that banner, the app records it:

```swift
Measure.trackEvent(name: "excess_payment_seen", attributes: [
    "bill_id": .string(statement.id),
    "excess_paise": .int(statement.excess),
])
```

Customers rarely report a double charge until the refund is late. This event surfaces it the moment they see it.

### Screen views and bug reports

Tabs and sheets don't go through a UIKit navigation controller, so the app reports them itself:

```swift
Measure.trackScreenView(name, attributes: ["app_version": .string(appVersion)])
```

Customers can report a problem by shaking the phone, from **Profile → Report a problem**, or from **Contact support** on the excess-payment banner. All three open Measure's bug report screen with the session attached, and say where the report came from:

```swift
Measure.launchBugReport(takeScreenshot: true, attributes: ["source": .string(source)])
```

### Keep card data out of screenshots

Measure attaches a screenshot to crashes and bug reports. Sensitive content is masked on the device before upload. SwiftUI views are masked by default, because the SDK can't inspect a SwiftUI hierarchy view by view. Settle unmasks static labels so screenshots stay readable, and marks card numbers, amounts and customer details explicitly:

```swift
Text(card.name).font(.headline).msrUnmask()
Text("••••  ••••  ••••  \(card.last4)").msrMask()
Text(formatRupees(paise: statement.outstanding)).msrMask()
```

Request and response bodies are not collected unless you opt a URL in from the dashboard ([Adaptive Capture](https://measure.sh/docs/adaptive-capture#http-events)). For a payments API, leave them off. Sensitive headers like `Authorization` are always blocked.

## The bug report

Check out `v2.4.0` and run the app on a simulator. On Home, tap **Pay bill**, keep **Total due**, choose Unity Bank and tap **Pay ₹18,450**. Approve on the bank page. Settle comes back and says:

> Payment didn't go through. Payment failed. You have not been charged.

Tap **Try again** and approve again. Wait ten seconds, then pull down to refresh Home. The red banner says you paid ₹18,450 more than your bill, and **Activity** lists two paid payments for the December bill. The gateway agrees:

```bash
curl -s localhost:4242/ledger
```

```
!! duplicate charge on bill bill_2026_12: pay_27b9ddbd, pay_06a47c1c
```

## Finding it in Measure

### Step 1: Find the customer's sessions

Search the sessions list by the customer's user ID. The session timeline puts every event from the session in order: screen views, taps, lifecycle changes, HTTP requests, custom events and logs.

![Session timeline for the failed payment](screenshots/01-session-timeline.png)

<!-- TODO: screenshot of the v2.4.0 session timeline, from the Pay tap to excess_payment_seen -->

Reading the timeline from the top:

1. Screen views for Home, then Pay.
2. The customer taps Pay, and `POST /payments` returns `201`.
3. The app goes to the background (Safari opens).
4. The app comes back to the foreground (the bank's redirect).
5. `GET /payments/pay_27b9ddbd` returns `200` in a few milliseconds.
6. `payment_result_shown` fires with `result: failed` and `server_status: processing`.
7. The customer taps **Try again**, and a second `POST /payments` returns `201` with a new payment ID.
8. When Home reloads after both payments have settled, `excess_payment_seen` fires.

The status request didn't fail and it didn't time out. The gateway answered quickly and correctly: the payment was `processing`. The app treated "not succeeded yet" as "failed".

### Step 2: Check how often this happens

One session is an anecdote. The traces show the pattern. Open `payment.confirm` in the traces view and look at the spans with status `error`. In 2.4.0, every one of them has `last_server_status: processing`. None of them is a real decline.

![payment.confirm spans, all with last_server_status = processing](screenshots/02-confirm-spans.png)

<!-- TODO: screenshot of payment.confirm spans filtered to status error -->

The `checkout.pay` trace shows the shape of the problem. `payment.confirm` takes a few milliseconds, while the bank needs seconds to settle. The app asks once, too early, and decides.

The `excess_payment_seen` events show what it costs. Each one is a customer who was charged twice.

### Step 3: Follow the request to the backend

Copy the `traceparent` from the `payment.confirm` span and search the gateway log for it. The bank moved the payment to `succeeded` 7 seconds after the app gave up. At month end, when everyone pays their card bill on the same two days, that gap gets longer.

### Step 4: The second shape of the bug

Some sessions look different. They end right after the app goes to the background. The next session starts with a cold launch, and its first entry is a warning log:

```
Ignoring bank return: no payment in progress   payment_id=pay_9c04e1aa
```

![A new session starting with the ignored bank return](screenshots/03-relaunch-session.png)

<!-- TODO: screenshot of the relaunched session: cold launch, warning log, POST /payments -->

iOS ended Settle while the customer was at the bank. That happens often on devices with little free memory, and banking apps are heavy. Settle kept the payment in progress in a property on an object that died with the process. When the bank's redirect relaunched the app, Settle had never heard of `pay_9c04e1aa`. Home showed the full amount still due and an active **Pay bill** button.

You can reproduce this one too. Start a payment, and while the bank page is open, swipe Settle away in the app switcher. Then approve the payment.

### Root causes

All three are in `PaymentCoordinator.swift` in `v2.4.0`:

1. **One status check decides the outcome.** `processing` is shown as `failed`.
2. **The payment in progress lives only in memory.** A relaunch loses it.
3. **Try again creates a new idempotency key.** The gateway's duplicate protection never gets a chance to work.

The third one turns a confusing message into a double charge.

## The fix (2.4.1)

### Save the payment before leaving the app

Before the app opens the bank page, it writes the payment in progress to Application Support:

```swift
public struct PendingPayment: Codable, Equatable, Sendable {
    public let request: PaymentRequest  // bill, amount, bank
    public let idempotencyKey: String
    public let startedAt: Int64         // Measure.getCurrentTime() at the Pay tap
    public var paymentId: String?

    public var reachedGateway: Bool { paymentId != nil }
}
```

When the app becomes active, or when the bank's redirect relaunches it, the coordinator checks this store first. If a payment is in flight, it confirms that payment. Home reads the same store, so after a relaunch it shows *"Payment of ₹18,450 in progress"* instead of an unpaid bill, and **Pay bill** is disabled.

### Never pay twice for a payment that reached the bank

Once the gateway has created a payment, the customer may have approved it. From then on, tapping Pay checks that payment instead of creating another:

```swift
func pay(_ request: PaymentRequest) async {
    if store.load()?.reachedGateway == true {
        await resumePendingPayment(via: "pay_tapped")
        return
    }
    // ...
}
```

### Keep the idempotency key until there is a final answer

The key is created once per payment and saved with it. If the create request timed out, **Try again** reuses the key, so the gateway returns the original payment instead of creating a new one:

```swift
var pending = store.load().flatMap { $0.request == request ? $0 : nil } ?? PendingPayment(
    request: request,
    idempotencyKey: UUID().uuidString,
    startedAt: Measure.getCurrentTime()
)
```

### Poll, and treat "processing" as its own state

`PaymentConfirmer` polls with backoff for about 45 seconds and only returns early on a final status. A timeout or a dropped connection counts as "don't know", not as a failure:

```swift
public var delays: [TimeInterval] = [1, 2, 3, 5, 8, 8, 8, 10]

for poll in 0...delays.count {
    if poll > 0 { try await sleep(delays[poll - 1]) }
    do {
        payment = try await gateway.fetchPayment(id: paymentId, timeout: requestTimeout, headers: headers)
    } catch is CancellationError {
        throw CancellationError()
    } catch {
        errors += 1   // says nothing about the payment
    }
    if payment?.status.isFinal == true { return Result(payment: payment, polls: poll + 1, errors: errors) }
}
```

If the bank still hasn't settled after the last poll, the app says so, with a **Check again** button:

> Unity Bank is still confirming your payment. Please don't pay again. Banks can take a few minutes at month end.

`PaymentConfirmer` and `PendingPaymentStore` are in `SettleKit`, which has no UIKit or Measure dependency. Their tests run with `swift test`, on macOS or Linux. One of them reproduces the bug against the mock gateway: a single check right after the redirect sees `processing`, and the confirmer sees `succeeded` about 11 seconds later.

```bash
SETTLE_GATEWAY_URL=http://localhost:4242 swift test --package-path SettleKit
```

### Keep the trace intact across a relaunch

When iOS ends the app mid-payment, the `checkout.pay` span ends with the process. In 2.4.1 the relaunched app starts it again, backdated to the saved Pay tap:

```swift
checkout = Measure.startSpan(name: "checkout.pay", timestamp: pending.startedAt)
checkout.setAttribute("resumed_from_saved_payment", value: true)
```

The trace now shows the full time the customer waited, including the time the app wasn't running. This only works because `startedAt` came from `Measure.getCurrentTime()`. Measure's clock is protected from device clock changes, so a backdated span still lines up with the rest of the session.

The confirm span also records `polls`, `poll_errors` and `last_server_status`. The checkout span records `returned_via`: `redirect`, `foreground`, `relaunch`, `manual_check`, `pay_tapped` or `idempotent_replay`.

## Checking the fix in production

Once 2.4.1 is out, the same telemetry tells you whether it worked. Filter by app version and compare 2.4.0 with 2.4.1:

- **`payment_result_shown` with `result: failed` and `server_status: processing` should drop to zero.** That combination is the bug. Any other `failed` is a real decline.
- **`excess_payment_seen` should stop for new payments.** The ones still coming in are customers double-charged on 2.4.0, and support can reach them before they write in.
- **`payment_result_shown` with `result: still_processing`** shows how often the bank takes longer than 45 seconds. If that number is high, you need a push notification when the payment settles, not a longer spinner.
- **The `polls` attribute on `payment.confirm`** shows how long settlement takes at real banks. Split it by `bank_id` on `checkout.pay` to see which bank is slow, and tune `delays` with that data.
- **`checkout.pay` spans with `resumed_from_saved_payment: true`** count how often the customer came back to a payment the app had lost track of. Before the fix, each of those was a customer who saw an unpaid bill.

![checkout.pay after 2.4.1, split by returned_via](screenshots/04-after-fix.png)

<!-- TODO: screenshot of checkout.pay spans on 2.4.1 -->

## What to take away

The worst payment bugs don't crash. The app gives a confident, wrong answer, and the customer acts on it. Crash reporting can't see that. You need:

- a trace that covers the whole payment, including the part where your app isn't running;
- an event recording what you told the customer, next to what the server knew;
- an event for the damage, like a double payment, so you see it before support does;
- a `traceparent` header, so the app's view and the backend's view meet on one request.

Measure gives you all of these with the SDK you already ship for crashes.

**Get started:** [Measure iOS SDK](https://measure.sh/docs/getting-started/ios) · [Performance tracing](https://measure.sh/docs/performance-tracing) · [Screenshot masking](https://measure.sh/docs/error-monitoring/screenshot-masking)
