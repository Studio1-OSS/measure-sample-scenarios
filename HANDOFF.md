# Handoff: Measure.sh samples and articles

This explains where each sample app and article stands, and what is left to do before publishing. Every article is a complete draft, and every project's tests pass. What's missing everywhere is screenshots from the Measure dashboard, and none of the apps has been run on a real phone yet. Rush Rider and Boundary run on an Android emulator and send their data to Measure: see [What has been checked](#what-has-been-checked).

## The tutorials

1. **Live streaming in React Native** (Boundary).
2. **Fintech, with privacy** (Settle): on-device masking, consent and India's DPDP Act.
3. **A delivery-partner app** (Rush Rider): background location, a foreground service, and proof-of-delivery photos on a weak network.

Rush, the Flutter sample, is an extra.

While editing, keep Boundary about the app's performance, not the video SDK's. Measure doesn't officially support tracking third-party SDKs such as a video player, because the data drifts when the SDK updates and Measure doesn't. The article already says this.

## The four apps

| Folder | App | Tutorial | State |
| --- | --- | --- | --- |
| [`boundary-live-stream-rn/`](boundary-live-stream-rn/) | Boundary: React Native and Expo, live cricket | 1. Live streaming | App and article done. Needs real Measure screenshots. |
| [`settle-payments-ios/`](settle-payments-ios/) | Settle: SwiftUI payments app | 2. Fintech and privacy | App and article done. Needs the case study, screenshots and a first build in Xcode. |
| [`rush-rider-android/`](rush-rider-android/) | Rush Rider: Kotlin and Compose rider app | 3. Delivery partner | App and article done. Needs screenshots, and one article section confirmed against real data. |
| [`rush-nye-flutter/`](rush-nye-flutter/) | Rush: Flutter food delivery with Shorebird | Extra | App and article done. Needs screenshots. |

Each folder has a `README.md` (what the app does, how to run it) and an `ARTICLE.md` (the draft post, in DEV format with `published: false`). Each app has a mock backend in `server/`, so nothing needs a real service.

Each project's versions are git tags, such as `rider/v1.0.0` (the bug) and `rider/v1.1.0` (the fix). The root [README](README.md) lists them all. If `git tag -l` shows nothing after you clone, the tags haven't been pushed yet.

## What has been checked

| App | Checked | Not checked yet |
| --- | --- | --- |
| Boundary | Tests, type check, the network simulator, an Android release build (x86_64, without real Measure keys), the app in a browser (without video, which the web build doesn't play), and both versions on an Android emulator. In three runs of about 4 minutes in the traffic spike, 1.0.0's video fell behind and stopped for good, and the fix's kept playing | A real phone, and any iOS build |
| Settle | The `SettleKit` package and its tests, on Linux, including a whole payment against the mock gateway | The iOS app itself has never been built |
| Rush Rider | Tests, Android lint, a debug build, photo uploads against the mock server, and both versions on an Android emulator: 1.0.0 failed all 3 uploads and stayed stuck, 1.1.0 uploaded first time in 5.1 seconds and delivered | A real phone, and the freeze after the photo |
| Rush | Tests and `flutter analyze` | On a phone or emulator |

## What each article still needs

Every article starts with an HTML comment headed `DRAFT. Before publishing:` that lists its own to-dos. Search each `ARTICLE.md` for `TODO`. In total there are 15 screenshot placeholders and one case-study placeholder.

### Boundary (live streaming)

- 3 screenshots: `playback.rebuffer` spans on 1.0.0, a session timeline with overlapping `/live` requests and a rebuffer, and rebuffer counts before and after the Expo update.
- On the Android emulator, 1.0.0's player stopped with a `BehindLiveWindowException` in the device log (named `ym` there, because release builds are obfuscated). Check that Measure shows it as the handled error `player error: …`, and consider a screenshot of it.
- The numbers come from the mock server's network simulator and from the web build under Chrome CPU throttling. With a 90-second traffic spike, 1.0.0 rebuffered 18 and 22 times in two runs, and the fix 0 times. JS stalls over 6× throttling dropped from 30 to 2. Re-check them against real Measure traces.

### Settle (fintech and privacy)

- **Case study:** a `TODO` in the draft note and one in "Why fintech teams hold back", for a published Measure customer story with its link.
- 3 screenshots: Home with the consent notice and Privacy screen, the consent notice, and `payment_result_shown` filtered to `result=failed, server_status=processing`.
- **It has never been built in Xcode.** The Swift package (`SettleKit`) and its tests were built and run on Linux, but the iOS app target needs a Mac with Xcode 15+ and XcodeGen. Expect small compile fixes on the first build.
- **Legal text:** the DPDP quotes and section numbers were checked against the Act's official text on India Code. It still isn't legal advice: have someone who knows the Act read those paragraphs.

### Rush Rider (delivery partner)

- 4 screenshots: the freeze after the camera (`BitmapFactory.decodeFile` on the main thread), `proof.upload` spans with `error_category=timeout` and `photo_kb` over 5000, `app_killed` and `location_gap` in one session, and `proof_upload_failed` by app version.
- **Confirm "Stuck at the door: what Measure showed".** That section describes what the dashboard should show. Check each point against a real run before publishing.
- The numbers come from the repo's tests: real JPEG compression in Robolectric, and uploads against the mock server's simulated basement signal. The full 12 MP photo (5,582 KB) failed 3 of 3 uploads on 1.0.0. On 1.1.0 the photo is compressed to 1600×1200 (222 KB) and uploaded on the first try, in 4–5 s.

### Rush (Flutter)

- 5 screenshots, listed in its `ARTICLE.md`.
- Its angle is Shorebird code push, and tagging every session with the patch number.

## Getting real Measure data

You need a Measure app for each platform (Android, iOS) and its API key and URL. Each project's README shows where to put them. Keys are never committed.

- **Android (Rush Rider and Boundary), no device needed:** run the **Android demos** workflow (Actions → Android demos → Run workflow). It builds the old and new versions, runs each on an emulator and replays the bug, so Measure gets sessions to compare. It needs the repository secrets `MEASURE_ANDROID_API_KEY` and `MEASURE_ANDROID_API_URL`. If the repo has moved to another organisation, add the secrets again there: they don't move with the repo. Each job uploads screenshots and logs as an artifact. The scripts are in `.github/scripts/`. The log ends with how much data was still waiting to be sent.
  - Both apps send to the same Measure app, and both have a version 1.0.0. Tell them apart by the names of their spans and events. For cleaner screenshots, create a second Android app in Measure for Boundary, save its key as `MEASURE_BOUNDARY_API_KEY`, and run the workflow for Boundary again.
  - The first run that sent data was [on 22 December](https://github.com/shivaylamba/measure-samples/actions/runs/51068202825). In Traces, Rush Rider's failed uploads are trace `5d9822ec03a7b928e2479fa32ed2a77d` (1.0.0), and the one that worked is `fe4880fb66911c66955d46acd4d399c5` (1.1.0).
  - The workflow kills Rush Rider with `kill -9`, so `app_killed` says `signaled` there. The article's `low_memory` needs a phone that is really short of memory: for that screenshot, use a low-end phone, or show the `signaled` one and say so.
  - Rush Rider 1.0.0 asks for a location only after the rider has moved 15 metres, so it also sends `location_gap` with `cause: no_fix` when they stand still. Filter on `cause: process_restarted` when you compare the versions.
- **Boundary on a phone:** an Expo development build, as described in its README.
- **Settle:** an iOS simulator on a Mac.

Run the old version first, then the new one, so the before-and-after screenshots come from the same app in Measure.

## Publishing checklist, per article

1. Replace every `TODO: screenshot` with a real capture, and every number the draft note says to re-check.
2. Upload the images to DEV and swap the relative paths for DEV's URLs.
3. Fill in `cover_image` in the front matter.
4. Delete the `DRAFT` comment.
5. Check that the links to this repo and its tags work from wherever the repo now lives.
6. Set `published: true`.

Suggested order: Rush Rider and Boundary first, since the workflow can produce their data without a phone. Then Settle, once it has been built on a Mac and the case study is in.
