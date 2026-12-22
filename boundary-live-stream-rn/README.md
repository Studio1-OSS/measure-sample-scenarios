# Boundary: monitoring a live sports streaming app in React Native with Measure

An Expo (React Native) app for watching a live cricket final, instrumented with [Measure](https://measure.sh). It goes with the article draft in [ARTICLE.md](ARTICLE.md).

In version 1.0.0, the video keeps buffering in the last overs of the final, exactly when everyone is watching. Nothing crashes. The cause is the app's own score overlay: it downloads the whole match every second, and when the API slows down under load, those requests pile up and take the bandwidth the video needs. The same polling also re-renders the whole screen every second and blocks the JavaScript thread. Measure shows both, and the fix ships as an over-the-air update.

![Boundary: home, watch, scorecard and win chance](screenshots/app-tour.png)

| Tag | What it is |
| --- | --- |
| `boundary/v1.0.0` | Store release. Rebuffers during the traffic spike, and the UI stutters every second. |
| `boundary/ota-1` | Expo update with the fix. The app version stays 1.0.0. |

## What's in the app

- **Home:** the live match with its score, and upcoming fixtures.
- **Watch:** live HLS video with a score overlay, then ball-by-ball commentary, scorecards and a win-probability chart. **Help** opens a bug report.
- **Schedule** and **Account**: settings, **Report a problem**, the app version and the installed update.

What Measure records:

| | |
| --- | --- |
| Automatic | JS and native crashes, HTTP requests (URL, status, timing), launches, CPU and memory, and the Expo update ID on JavaScript spans and events |
| OTA patches | `withMeasureConfig` in `metro.config.js` gives each production bundle a patch ID; `upload_patch.sh` uploads its source map |
| Spans | `watch.session`, `match.load`, `playback.startup`, `playback.rebuffer` (with the match phase, the over and the number of score requests in flight) and `js.stall` |
| Events | `watch_started`, `stream_health` every 30 seconds (rebuffers, JS stalls, score requests and data), `watch_ended` |
| Screens | `trackScreenView` on every route change |
| Tracing | API requests send a `traceparent` header; the server logs it |
| Bug reports | Shake the phone, **Help** on the Watch screen, or **Report a problem** |

**The video player isn't instrumented.** Measure doesn't officially support tracking third-party SDKs such as a video player: when the SDK updates and Measure doesn't, the data drifts. Boundary records the *app's* view of playback instead, from the status events `expo-video` hands to the app, plus the app's own requests and JS thread.

## Run it

You need Node 20+, ffmpeg, and Android Studio or Xcode for a development build. Run everything from this folder:

```bash
cd boundary-live-stream-rn
npm install
```

1. Generate the video and start the mock server. It replays the final from the 17th over, a ball every 8 seconds, with a traffic spike from the 18th over:

   ```bash
   npm run make-stream
   npm run server
   ```

2. Create an Android and an iOS app in Measure, then put their keys in `.env.local`:

   ```bash
   cp .env.example .env.local
   ```

3. Build and run the app. The Expo config plugin adds the Measure SDKs to the native projects:

   ```bash
   npx expo run:android
   ```

The keys are written into the native projects when Expo generates them. If you add or change keys after the first build, run `npx expo prebuild --clean` and build again. Without a key the app still runs, but Measure doesn't start.

The Android emulator reaches the server on `10.0.2.2`. On a phone, set `EXPO_PUBLIC_BOUNDARY_API` in `.env.local` to your computer's LAN address.

To see the bug, run `git checkout boundary/v1.0.0`, build, open **Watch live** and wait for the 18th over.

### Ship the fix as an update

After `eas update:configure` (set `EAS_UPDATE_URL` in `.env.local`), export the update with source maps, publish it, and upload each platform's source map so crashes from the update are symbolicated:

```bash
git checkout boundary/ota-1
npx expo export --source-maps
npx eas-cli@latest update --skip-bundler --branch production --message "Stop the score overlay starving the video"
node_modules/@measuresh/react-native/scripts/upload_patch.sh --api_key "$MEASURE_ANDROID_API_KEY" --api_url "$MEASURE_ANDROID_API_URL" --path_to_sourcemap dist/_expo/static/js/android/<bundle>.hbc.map --patch_version "Stop the score overlay starving the video"
```

Repeat the upload with the iOS key and the iOS source map.

### Reproduce it without a phone

`tools/network-sim.ts` runs two simulated viewers at once, one with 1.0.0's polling and one with the fix's `ScorePoller`, each with an HLS player model and its own bandwidth budget:

```bash
SPIKE=always node server/boundary_server.mjs
npm run demo:network
```

Example output from a 90-second run:

```
1.0.0  rebuffers 22, stalled   8.7s of 90s, startup 3.5s, segments 40, score requests 89, score data 7276 KB, most score requests at once 5
fix    rebuffers  0, stalled   0.0s of 90s, startup 2.7s, segments 47, score requests 29, score data 90 KB, most score requests at once 1
```

## Tests

```bash
npm test
npm run typecheck
```

## Layout

- `src/app/`: screens (Expo Router).
- `src/live/`: score polling (`useLiveScore`, `LiveScoreFeed`, `ScorePoller`), the score projection, and scorecards built from balls.
- `src/telemetry/`: the Measure wrapper, `PlaybackMonitor`, `JsStallMonitor`, `StreamHealth` and `WatchSession`.
- `server/`: the mock backend (`boundary_server.mjs`), the match simulation and the stream generator.
- `tools/network-sim.ts`: the side-by-side network simulation.

The screenshots are from the web build of the app, where the HLS video doesn't play.
