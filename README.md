# Measure.sh samples

Sample mobile apps monitored with [Measure.sh](https://measure.sh), the open source tool for monitoring mobile apps. Each app tells the story of a real kind of production bug: the release with the bug, the fix, and how Measure finds it and proves the fix worked.

| Project | Platform | Industry | The bug |
| --- | --- | --- | --- |
| [Rush](rush-nye-flutter/) | Flutter, Shorebird | Food delivery | On New Year's Eve, checkout turns grey from 22:15. Nothing crashes. Two Shorebird patches fix it and make checkout faster. |
| [Settle](settle-payments-ios/) | iOS, SwiftUI | Fintech | Monitoring a payments app under India's DPDP Act: consent, an allowlist and a CI privacy audit, so nothing personal reaches Measure. And the double-charge bug it still caught. |
| [Rush Rider](rush-rider-android/) | Android, Kotlin, Compose | Food delivery (riders) | Riders get stuck at the door: the proof-of-delivery photo won't upload on a weak signal, the app freezes after the camera, and Android kills it mid-shift. One cause, the full 12 MP photo. |
| [Boundary](boundary-live-stream-rn/) | React Native, Expo | Live sports streaming | In the final overs of a cricket final, the video keeps buffering. The app's own score overlay is taking the bandwidth, and the UI stutters every second. The fix ships as an Expo update. |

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
