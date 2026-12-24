---
title: Monitoring a fintech app under India's DPDP Act. Debug a double charge without collecting personal data
published: false
description: How to set up Measure.sh in a SwiftUI payments app so it collects nothing personal, asks for consent, and still catches a real double-charge bug. With a privacy audit that runs in CI.
tags: ios, fintech, privacy, observability
cover_image:
---

<!--
DRAFT. Before publishing:
- TODO: add a published Measure fintech customer story, with its link, in the "Why fintech teams hold back" section.
- Run the app on a simulator with your Measure keys and replace each "TODO: screenshot" with a real capture from the dashboard.
- DEV needs uploaded images: replace the relative screenshot paths with the URLs DEV gives you.
- This is not legal advice. The DPDP quotes and section numbers were checked against the Act's official text on India Code, but have someone who knows the Act read those paragraphs before publishing.
-->

Ask a fintech team in India why they don't record sessions from their app, and you'll hear some version of: *"Legal won't let us."*

They're not wrong to be careful. A session replay tool that sees a card number, a PAN or a customer's phone number has just copied personal data to a third party. India's Digital Personal Data Protection (DPDP) Act asks for consent, purpose limitation and data minimisation. The GDPR asks the same for customers in Europe. "We needed it for debugging" doesn't cover data you never needed in the first place.

But payments are exactly where you need to see what happened on the phone. The worst bugs in a payments app don't crash. The app tells the customer something false, and the customer acts on it.

This post does both. Settle is a SwiftUI app for paying a credit card bill, monitored with [Measure.sh](https://measure.sh). It:

- collects **nothing personal**: no names, numbers, amounts, card details or typed text;
- **asks first**, and stops collecting the moment the customer says no;
- **checks itself in CI**, with a privacy audit that fails the build if personal data would reach Measure;
- and still caught a bug that charged customers twice.

All the code is in this repository. `settle/v2.4.0` has the double-charge bug, `settle/v2.4.1` fixes it, and `settle/v2.5.0` adds the privacy layer described here.

## TL;DR

- **Measure's defaults already do most of the work.** Screenshots are masked on the phone, all text and media by default. HTTP bodies aren't collected. Auth and cookie headers are always dropped. Layout snapshots record view types, never text.
- **Your own code is the gap.** Custom attributes, error messages and the user ID go to Measure exactly as you send them. Settle sends them through an allowlist, scans every value for Indian identifiers (PAN, card numbers, Aadhaar, mobile numbers, email, UPI IDs), and reports errors as a category instead of a message.
- **The dashboard can override the app.** Settings changed on Measure's dashboard replace the ones in the app. So the rules that must never change live in the app's code, and only owners and admins can change the dashboard's.
- **Consent is a switch on Measure itself.** Settle initializes Measure with `autoStart: false`, starts it only after the customer agrees, and calls `stop()` and `clearUserId()` when they change their mind.
- **It's enough to debug.** The double charge in 2.4.0 was found from event names, statuses and counts. Not one of them is personal data.

## Built with SwiftUI and Measure.sh

| Part | What it does in Settle |
| --- | --- |
| SwiftUI, iOS 16+ | Home, a pay sheet with receipts, Activity, Profile and a Privacy screen |
| Measure iOS SDK 0.19.1 | Crashes, hangs, launches, HTTP timings and session timelines, plus custom spans, events and bug reports |
| SettleKit | The payment flow, the telemetry policy, the PII detector and consent, with no UIKit or Measure dependency, so all of it runs in `swift test` |
| Node mock gateway | The account, payments and bank pages. Its error messages name the customer, as real gateways' often do |

<!-- TODO: screenshot of Home, the consent notice and the Privacy screen -->

## Why fintech teams hold back

<!-- TODO: one or two sentences on a published Measure fintech customer story, with a link. -->

Here is everywhere personal data can leak from a mobile app into a monitoring tool, and who stops it in Settle:

| Where it leaks | Measure, by default | What Settle adds |
| --- | --- | --- |
| Screenshots | Masked on the phone before upload. The default level masks all text, inputs, images and video. In iOS SDK 0.19.1 a native crash comes without one, so they only appear in bug reports | Spells the level out in code, so a reviewer can see it |
| Layout snapshots | View types and accessibility identifiers only, never text | No personal data in accessibility identifiers |
| Tap events | Up to 32 characters of a tapped view's text, unless an `msrMask()` covers it. Input fields are never read | `msrMask()` on tappable views that show amounts |
| HTTP | URL, method, status and timing. Bodies only for URLs you opt in | Opts in nothing. URLs carry IDs, never names or numbers |
| HTTP headers | `Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key` and other auth headers are dropped | Adds its own session header to the list |
| Logs | Not collected from the system log unless turned on | Keeps it off, and drops any log that matches a personal-data pattern |
| Custom spans, events and attributes | Sent exactly as the app gives them | An allowlist, and a scan of every value |
| Errors | Type and message, as the app reports them | A category and a status code, never the message |
| User ID | Whatever the app sets | An internal reference, cleared when consent is withdrawn |

The first six rows are Measure's job, and its defaults are good. The last three are yours, because no SDK can know that the string you just sent contains a PAN.

## Setting up Measure for a payments app

Settle spells out Measure's privacy settings, even where they're the defaults, so a reviewer can read them and an SDK update can't change them quietly:

```swift
static let measureConfig = BaseMeasureConfig(
    // Nothing is collected until the customer agrees.
    autoStart: false,
    // Never collect request or response bodies.
    httpTrackRequestForUrls: [],
    httpTrackResponseForUrls: [],
    // Measure's default blocked headers, plus Settle's session header.
    // Setting this list replaces the defaults, so they're repeated here.
    httpBlockedHeaders: ["Authorization", "Cookie", "Set-Cookie", "Proxy-Authorization",
                         "WWW-Authenticate", "X-Api-Key", "X-Settle-Session"],
    // Mask all text, inputs, images and video in screenshots, on the phone.
    screenshotMaskLevel: .allTextAndMedia,
    // Don't collect os_log output, and drop any log that looks like personal data.
    logAutocollectEnabled: false,
    logIgnorePatterns: PIIDetector.logIgnorePatterns
)
```

### The dashboard can change these

These are starting values. Measure fetches its SDK settings from the dashboard, and those replace the app's. That's useful: you can turn on body capture for one URL while debugging, without a release. It also means anyone who can edit the dashboard settings can undo your privacy settings. Two things follow:

- **Keep the rules that must never change in the app's code.** That's what Settle's telemetry policy is for.
- **Limit who can change the dashboard.** In Measure, only the Owner and Admin roles can change an app's SDK settings and data retention. Give engineers the Developer role: they can debug everything, but can't turn on body capture.

### Keep the data where you choose

Measure is open source and you can [host it yourself](https://measure.sh/docs/hosting), in your own cloud account and region. For a DPDP review, "our monitoring data stays on our own servers in Mumbai, and nobody else processes it" is a much shorter conversation than a list of a SaaS vendor's sub-processors. Retention is set per app on the dashboard. Settle shows both the region and the retention to the customer on its Privacy screen.

## Settle's privacy layer

### 1. Ask first, and mean it

Session data tied to a customer reference is personal data under the DPDP Act, even with no name in it: the Act covers "any data about an individual who is identifiable by or in relation to such data" (section 2(t)). So Settle shows a short notice at first launch, as section 5(1) asks: what it collects and why, how to turn it off, and how to complain, including to the Data Protection Board. Measure doesn't start until the customer answers, and consent has to be "free, specific, informed, unconditional and unambiguous" (section 6(1)), so the notice has a plain **Not now** next to **Share diagnostics**.

```swift
func allow() {
    consent = store.grant()
    telemetry.enabled = true
    Measure.start()
    telemetry.setUserId(customerRef)
}

func decline() {
    consent = store.decline()
    telemetry.enabled = false
    Measure.clearUserId()
    Measure.stop()
}
```

The same switch is in **Profile → Privacy & diagnostics**, because the Act says withdrawing consent should be as easy as giving it (section 6(4)). When the notice changes, its version number goes up and customers who agreed to the old one are asked again.

<!-- TODO: screenshot of the consent notice -->

### 2. An allowlist for everything the app sends

Measure's SDK sends custom attributes exactly as you give them. One `setAttribute("customer_email", …)` in a hurried fix, and personal data is in your monitoring. Settle lists every span, event, screen and log message it may send, and gives every attribute key a rule for its value:

```swift
attributes: [
    "bank_id": .identifier,                                   // like "unity"
    "result": .oneOf(["succeeded", "failed", "still_processing"]),
    "server_status": .oneOf(["requires_action", "processing", "succeeded", "failed", "unknown"]),
    "polls": .int(0...100),
    "resumed_from_saved_payment": .bool,
    // ...
]
```

An identifier is lowercase letters, digits and a few separators, at most 64 characters. A sentence, an address or `Aarav Mehta` can't pass. A lowercase `aarav` could, so the rule is only for IDs and codes that Settle or its gateway makes, never for something a person typed. Every value is also scanned for personal data, so even an allowed key can't carry a phone number. Anything that fails is dropped before it reaches the SDK, and reported. Debug builds stop on it, so the fix is to add the attribute to the policy, where a reviewer sees it.

The list does double duty: it's the honest answer to "what do you collect?" in a DPDP review, and the Privacy screen shows it to customers.

### 3. Detecting Indian identifiers

`PIIDetector` looks for PAN, card numbers, Aadhaar numbers, mobile numbers, email addresses and UPI IDs. Checksums keep false positives down: a card number must pass the Luhn check and an Aadhaar number the Verhoeff check UIDAI uses.

Its first version flagged two things that weren't personal data, and the tests caught both. A traceparent's hex digits contained `7169203331`, which looks like a mobile number. And a millisecond timestamp, `1797000000000`, happens to pass the Luhn check. Numbers now have to stand alone, not inside a hex string, and card numbers have to start with a real network prefix.

A detector can't find a name or an address, though. That's why the allowlist, not the detector, is the main defence. Every value is a number, a yes or no, a word from a fixed list, or an ID that Settle makes itself, so there's no attribute a name belongs in.

### 4. Errors as categories

Error messages are where personal data leaks most quietly. Settle's mock gateway answers a too-small payment like a lot of real gateways do:

```json
{ "error": "amount_too_small",
  "message": "Payment for Aarav Mehta (aarav.mehta@example.com, +91 98200 41736) rejected: the minimum is ₹100." }
```

The app can show that to the customer. It never sends it anywhere. Measure gets the category, the status code and the gateway's error code, which is an identifier:

```swift
telemetry.trackError(ErrorCategory.of(error), ["step": .string("create")]
    .merging(ErrorCategory.details(of: error)) { a, _ in a })
// gateway_4xx, http_status 422, gateway_code amount_too_small
```

### 5. A privacy audit in CI

The payment flow lives in SettleKit, so it runs in `swift test` on macOS or Linux. Every payment test records what would have been sent to Measure and ends with an audit:

```swift
override func tearDown() async throws {
    // Every test in this file ends with the privacy audit.
    recorder.assertNoPersonalData()
}
```

One test runs a whole payment against the gateway, whose account and error responses contain the customer's name, email and phone number. Another checks that every span, event and screen name in the app's code is in the policy, and that only the few files that wrap or set up the Measure SDK call its tracking functions. A new telemetry call that skips the review fails the tests.

## Is that enough to debug? A real incident

Privacy that makes bugs impossible to find won't survive the first incident. So here's the one Settle shipped in 2.4.0.

Every payments team knows the ticket: *"Your app said my payment failed, so I paid again. Now I've been charged twice."*

Netbanking sends the customer out of the app: Settle creates a payment, opens the bank's page, the customer approves, and the bank redirects back to `settle://payment-return`. Then the app asks the gateway for the result. The bank approves instantly but settles a few seconds later.

These are the signals Settle records for a payment. They're all on the allowlist, and none of them is personal:

| Signal | What it says |
| --- | --- |
| `checkout.pay` span, with `payment.create`, `payment.bank_handoff` and `payment.confirm` | Where the time went |
| `payment_result_shown` with `result` and `server_status` | What the customer was told, next to what the gateway knew |
| `last_server_status` and `polls` on `payment.confirm` | What the app saw when it decided |
| `returned_via` on `checkout.pay` | How the customer got back: redirect, relaunch, a second Pay tap |
| `excess_payment_seen` with `bill_id` | A customer saw that they'd paid more than the bill. No amount: the event only needs to exist to be counted |

### What Measure showed

<!-- TODO: screenshot of payment_result_shown filtered to result=failed, server_status=processing -->

- **`payment_result_shown` with `result: failed` and `server_status: processing`.** The app told customers the payment failed while the gateway said it was still going through.
- **`payment.confirm` took a millisecond**, with `last_server_status: processing` on every failed one. The app asked once, right after the redirect, and decided. The bank needed 7 seconds.
- **A second `checkout.pay` a few seconds later**, and then `excess_payment_seen`. Try again had created a second payment.
- **Some sessions ended at the bank**, and the next one started with a warning that the bank's return was ignored: iOS had ended the app, and 2.4.0 kept the payment in progress only in memory.

### Three root causes, one release

1. **One status check decided the result.** `processing` was shown as `failed`.
2. **The payment in progress lived in memory.** A relaunch lost it.
3. **Try again made a new idempotency key**, so the gateway created a second payment.

2.4.1 polls for up to 45 seconds and shows "still processing" as its own state, saves the payment in progress to disk, keeps the idempotency key until there's a final answer, and checks an existing payment when Pay is tapped again. The tests cover each of these, with the privacy audit at the end of every one:

| Against the mock gateway | 2.4.0 | 2.4.1 |
| --- | --- | --- |
| Bank settles 7 s after approval | "Payment failed" after one check | "Payment successful" after 5 polls, about 11 s |
| Try again | A second payment: ₹36,900 on an ₹18,450 bill | Not offered. The payment succeeded |
| iOS ends the app at the bank | The bill shows as unpaid, Pay enabled | "Payment in progress" after relaunch |

Not one of the signals that found this bug needed a name, a number or an amount.

## What this can't do for you

- **It isn't legal advice.** The DPDP Act also covers notices in English or any Eighth Schedule language (section 5(3)), Consent Managers (section 6(7)), children's data (section 9) and breach reporting (section 8(6)), and the DPDP Rules add detail. Talk to someone who knows them.
- **Bug reports contain what customers type.** Measure attaches a masked screenshot and the session timeline, but the description is free text. Settle asks customers not to include card or account details, and only offers bug reports when diagnostics are on.
- **A detector can't find everything.** Names and addresses don't have checksums. The allowlist is the real guard; the detector is the backstop.
- **The customer reference is still personal data.** It's pseudonymous, not anonymous, which is why it's behind consent and cleared on withdrawal.

## What to take away

- **Start from Measure's defaults, then write them down.** Masked screenshots, no bodies and blocked auth headers are already the defaults. Spelling them out makes them reviewable.
- **The SDK protects the screen. You protect your own data.** Allowlist attributes, send error categories instead of messages, and use an internal reference as the user ID.
- **Lock down the dashboard, not just the app.** Dashboard settings override the app's. Only owners and admins should be able to turn on body capture.
- **Put the privacy check in CI.** A test that fails on a phone number in telemetry is worth more than a policy document nobody reads before a hotfix.
- **Minimised telemetry still finds real bugs.** What the customer was told, what the server knew, and how long each step took is enough.

Measure.sh is open source and you can [host it yourself](https://measure.sh/docs/hosting). Start with the [docs](https://measure.sh/docs) or the [GitHub repo](https://github.com/measure-sh/measure). The code for this post is in [measure-sample-scenarios](https://github.com/Studio1-OSS/measure-sample-scenarios/tree/main/settle-payments-ios).
