# Measure.sh samples

Sample mobile apps monitored with [Measure.sh](https://measure.sh), the open source tool for monitoring mobile apps. Each app tells the story of a real kind of production bug: the release with the bug, the fix, and how Measure finds it and proves the fix worked.

| Project | Platform | Use case |
| --- | --- | --- |
| [Boundary](boundary-live-stream-rn/) | React Native, Expo | Live sports streaming: keep the video playing when everyone tunes in |
| [Settle](settle-payments-ios/) | iOS, SwiftUI | Fintech: debug payments without collecting personal data |
| [Rush Rider](rush-rider-android/) | Android, Kotlin, Compose | Delivery partners: an app that works all shift, on weak signal |
| [Rush](rush-nye-flutter/) | Flutter, Shorebird | Food delivery: fix a broken checkout on the busiest night of the year |

## Use cases

### Boundary: live sports streaming

**Who it's for:** teams with live video in a React Native app, such as sports, news or events.

**The problem:** in the last overs of a cricket final, the video keeps buffering and nothing crashes. The app's own score overlay downloads the whole match every second and takes the bandwidth the video needs.

**What Measure shows:** a span for every rebuffer, with the number of score requests in flight at that moment, and a span for every long stall of the JavaScript thread. The fix ships as an Expo update, and Measure tells updated and older installs apart.

### Settle: payments and privacy

**Who it's for:** fintech teams that want to monitor their app but can't let customer data leave the phone.

**The problem:** some payments that went through were shown as failed, so customers paid twice. The team needs to see what happened without sending names, phone numbers, amounts or account details to a monitoring tool.

**What Measure shows:** what the payment server said next to what the customer saw, using only IDs and categories. The app asks for consent first (India's DPDP Act), limits its own events to an allowlist, and has tests that check them for personal data. Measure masks screenshots on the phone before upload.

### Rush Rider: delivery partners

**Who it's for:** teams whose drivers or riders depend on an app for a whole shift: food delivery, ride share, field service.

**The problem:** riders get stuck at the customer's door. The proof-of-delivery photo won't upload on a weak signal, the app freezes after the camera, and Android closes it mid-shift, so the customer's map stops moving. One cause explains all three: the full 12 MP photo.

**What Measure shows:** freezes, network type and memory without extra code, plus spans for each photo upload and events for location gaps and for the times Android killed the app.

### Rush: food delivery

**Who it's for:** Flutter teams that ship fixes with Shorebird code push.

**The problem:** on New Year's Eve, checkout turns grey from 22:15 and nobody can order. Nothing crashes.

**What Measure shows:** the unhandled error behind the grey screen, and which Shorebird patch each session ran, so the team can see that the fix worked. The checkout trace then shows two slow requests that a second patch runs together.

## What's in the repo

Picking up the articles? Start with [HANDOFF.md](HANDOFF.md): where each app and article stands, and what's left before publishing.

Each folder has:

- `README.md`: what the app does and how to run it;
- `ARTICLE.md`: a draft blog post that walks through the bug, the investigation in Measure and the fix;
- a mock backend in `server/`, so the app runs without any real service.

## Versions

Each project's versions are git tags with the project's name in front:

| Tag | What it is |
| --- | --- |
| `rush/release-1.0.0` | Rush store release, with the bug |
| `rush/patch-1` | Shorebird patch that fixes checkout |
| `rush/patch-2` | Shorebird patch that makes checkout faster |
| `settle/v2.4.0` | Settle release, with the bug |
| `settle/v2.4.1` | Settle release with the fix |
| `settle/v2.5.0` | Settle's privacy layer: consent, telemetry policy, PII detection and the privacy audit |
| `rider/v1.0.0` | Rush Rider release, with the bug |
| `rider/v1.1.0` | Rush Rider release with the fix |
| `boundary/v1.0.0` | Boundary store release, with the bug |
| `boundary/ota-1` | Expo over-the-air update with the fix |

`main` has the latest version of every app.

```bash
git checkout rush/release-1.0.0   # see the bug
git checkout main                 # back to the latest
```

## Measure credentials

The apps read the Measure API key and URL from files that are not committed: `~/.gradle/gradle.properties` and `ios/Flutter/Measure.xcconfig` for Rush, `Config/Secrets.xcconfig` for Settle, `.env.local` for Boundary, `local.properties` for Rush Rider. Each project's README shows where to put them.

## Run the Android samples on GitHub Actions

No Android device or emulator? The **Android demos** workflow builds Rush Rider and Boundary, runs each on an emulator, and replays the bug in the old version and the new one, so your Measure dashboard gets real sessions to compare.

1. Create an **Android** app in Measure, and add its key and URL as repository secrets: `MEASURE_ANDROID_API_KEY` and `MEASURE_ANDROID_API_URL` (Settings → Secrets and variables → Actions).
2. Actions → **Android demos** → Run workflow.
3. When it finishes (about 30–45 minutes per app), each run's artifact has screenshots, the device log and the demo server's log, and the sessions are in Measure.
