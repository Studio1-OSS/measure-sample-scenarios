---
title: The stream froze in the final over. Debugging a React Native live sports app with Measure.sh
published: false
description: A live cricket app rebuffers in the last overs of a final, and nothing crashes. Measure.sh traces show the app's own score overlay starving the video. We fix it and ship the fix as an Expo update.
tags: reactnative, expo, mobile, observability
cover_image:
---

<!--
DRAFT. Before publishing:
- Run the app on a device with your Measure keys and replace each "TODO: screenshot" with a real capture from the dashboard.
- DEV needs uploaded images: replace the relative screenshot paths with the URLs DEV gives you.
- The numbers below come from the mock server and the simulator in this repo, from the web build under Chrome's CPU throttling, and from three runs of each version on an Android 14 emulator. Re-check them against your own Measure traces on a real phone.
-->

The last over of a cricket final is the moment a streaming app exists for. Millions of people open it at once, and the ones who were already watching don't blink.

That's when Boundary's video started buffering. Every few seconds, in the 18th, 19th and 20th overs, the picture froze and the spinner came up. For some viewers it never came back. Nothing crashed. The crash-free rate stayed at 100%, the video CDN was healthy, and the API was slow but up.

I built Boundary, an Expo (React Native) app for watching a live T20 final, to show how that happens and how [Measure.sh](https://measure.sh) finds it. The cause wasn't the video at all. It was the app's own score overlay.

All the code is in this repository. `boundary/v1.0.0` is the store release, and `boundary/ota-1` is the fix, shipped as an Expo update.

## TL;DR

- **The score overlay starved the video.** 1.0.0 downloaded the whole match, about 80 KB and growing, every second. When the API slowed down in the final overs, the requests piled up, up to 5 at once, and took the bandwidth the video needed.
- **Only when it mattered.** In this repo's simulator, 1.0.0 rebuffered 18 and 22 times in 90 seconds of traffic spike, and never on a quiet day. The fix never rebuffered.
- **On Android, the video died.** In all three runs on an emulator, 1.0.0's video fell so far behind that it stopped for good, while the score kept updating. With the fix it kept playing.
- **The UI stuttered too.** Every poll re-rendered the whole Watch screen. Under 6× CPU throttling in the web build, that blocked the JavaScript thread for up to 210 ms once a second. After the fix: 2 short stalls in 30 seconds, the longest 55 ms.
- **Measure tells the two problems apart.** `playback.rebuffer` spans carry the number of score requests in flight, and `js.stall` spans show the blocked JS thread.
- **The fix ships over the air, and Measure knows.** The React Native SDK adds the Expo update ID to its spans and events by itself, and a Metro wrapper gives every bundle a patch ID, so crashes from the update can be symbolicated with its own source map.

## Built with Expo, expo-video and Measure.sh

| Part | What it does in Boundary |
| --- | --- |
| Expo SDK 58, React Native 0.88, Expo Router | The app: home, watch, schedule and account |
| `expo-video` | Plays the live HLS stream |
| `expo-updates` | Ships the fix over the air |
| `@measuresh/react-native` 0.7.2 | Crashes, HTTP, launches, CPU and memory, session timelines and bug reports, plus custom spans and events |
| Node mock server | Replays a T20 final ball by ball, serves a live HLS stream and the score APIs, and simulates a traffic spike |

![Boundary: home, watch, scorecard and win chance](screenshots/app-tour.png)

Setting up Measure in an Expo app takes a config plugin and one line of JavaScript. The plugin adds the native Android and iOS SDKs, puts the API keys in the native projects, and adds Measure's OkHttp interceptor so `fetch` calls are tracked on Android. Boundary reads the keys from the environment, so they never land in git:

```ts
// app.config.ts
plugins: [
  ['@measuresh/react-native', {
    androidApiKey: process.env.MEASURE_ANDROID_API_KEY,
    androidApiUrl: process.env.MEASURE_ANDROID_API_URL,
    iosApiKey: process.env.MEASURE_IOS_API_KEY,
    iosApiUrl: process.env.MEASURE_IOS_API_URL,
  }],
],
```

```ts
// src/app/_layout.tsx
Measure.init({ config: new MeasureConfig({}) })
  .then(() => Measure.onShake({ handler: () => reportProblem('shake') }));
```

One more line matters for an app that ships over the air. Measure's Metro wrapper gives every production bundle a patch ID, which the SDK attaches to every event and span:

```js
// metro.config.js
const { getDefaultConfig } = require('expo/metro-config');
const { withMeasureConfig } = require('@measuresh/react-native/metro');

module.exports = withMeasureConfig(getDefaultConfig(__dirname));
```

## What a live stream needs from monitoring

| Question | How Boundary answers it |
| --- | --- |
| How long until the first frame? | `playback.startup` span, from opening the match to the first frame |
| How often does playback stop, and when? | `playback.rebuffer` span for every stall, with the match phase and the over |
| Did the player give up? | A handled error, `player error: …`, with the match phase and the score requests in flight |
| Is the app competing with the video for the network? | `score_requests_in_flight` on every rebuffer span, and score data per 30 seconds |
| Is the JavaScript thread blocked? | `js.stall` span for every stall of 250 ms or more |
| What did a whole viewing session look like? | `stream_health` every 30 seconds, and `watch_ended` |
| Which build was the viewer running? | Measure adds the app version and the Expo update ID itself |

### The player SDK is a black box, on purpose

Measure doesn't officially support tracking third-party SDKs such as a video player: when the player updates and Measure doesn't, the data drifts. So Boundary doesn't reach inside the player. It records the *app's* view of playback, from the status events `expo-video` hands to every app:

```ts
useEventListener(player, 'statusChange', ({ status, error }) => session.playback.statusChanged(status, error));
```

```ts
statusChanged(status: VideoPlayerStatus, error?: { message: string }) {
  if (status === 'loading' && this.hasPlayed && !this.rebuffer) {
    // Playback stopped to wait for data.
    this.rebuffer = this.tracer.startSpan('playback.rebuffer', this.context());
  } else if (status === 'readyToPlay') {
    this.endRebuffer(true);
  } else if (status === 'error') {
    // The player gave up. The app didn't crash, so report it ourselves.
    this.endRebuffer(false);
    this.tracer.trackError(new Error(`player error: ${error?.message ?? 'unknown'}`), this.context());
  }
}
```

`this.context()` is what makes the span useful: the match phase, the over, and how many score requests the app had in flight when playback stopped.

### Watch the JavaScript thread yourself

Measure records ANRs on Android and app hangs on iOS, both on the main thread. In React Native, the UI can freeze while the main thread is fine, because the JavaScript thread is busy. Boundary checks for that with a timer that should fire every 100 ms. When it fires late, something held the JS thread for that long:

```ts
tick() {
  const lag = this.clock() - this.expectedAt;
  if (lag >= this.thresholdMs) this.onStall(lag, this.expectedAt);
  this.schedule();
}
```

The monitor is off while the app is in the background. Timers pause there, and the first one after coming back would report the whole time away as one long stall.

Every stall of 100 ms or more is counted in `stream_health`, and stalls of 250 ms or more get their own `js.stall` span, backdated to when the stall started.

### One event every 30 seconds, not one per poll

A score request every second is too many events to send. `StreamHealth` counts instead and sends one `stream_health` event every 30 seconds: rebuffers and how long they took, JS stalls, score requests, score data in KB, the slowest score request and the most score requests in flight at once.

## What Measure.sh never sees

Boundary has no accounts, but the same rules apply to any streaming app with logins and payments:

- **Request and response bodies aren't collected.** Measure keeps the URL, method, status and timing. Bodies are off by default, and headers such as `Authorization` are always blocked.
- **Attributes are IDs, phases and numbers.** Match ID, over, phase, counts and durations. Nothing the viewer typed.
- **Screenshots are masked on the phone before upload.** Measure attaches one to crashes and bug reports.

## The final over: what Measure showed

Check out `boundary/v1.0.0`, start the server and open **Watch live**. The replay starts in the 17th over. From the 18th over the server simulates the spike: the full score API takes 1.5 to 3.5 seconds, and each viewer's connection drops to 1.6 Mbps, shared between the video and the API, like a phone on a crowded network.

<!-- TODO: screenshot of the playback.rebuffer spans in Measure, filtered to app version 1.0.0 -->

**The rebuffers cluster in the death overs.** Filter `playback.rebuffer` spans by `match_phase`. They're almost all `death` and `final_over`. And nearly every one has `score_requests_in_flight` of 3 or more.

**The session timeline shows why.** Open one of those sessions. Between the rebuffers, the HTTP events show `GET /matches/final-2026/live` once a second, each taking 2 to 4 seconds. The app asks again before the last answer arrived.

<!-- TODO: screenshot of the session timeline with overlapping /live requests and a rebuffer -->

**`stream_health` puts a number on it.** In 1.0.0, a 30-second window during the spike has about 30 score requests and over 2 MB of score data. The video needs about 130 KB a second. On a 1.6 Mbps connection, the score overlay was taking more than a third of the bandwidth just to repaint a number that changes every 8 seconds.

**For some viewers, the video never comes back.** A live HLS stream only offers its last few seconds, 12 in this demo. A player that keeps stalling falls further and further behind, until the part it needs next is gone. On Android, ExoPlayer then throws a `BehindLiveWindowException`, `expo-video` reports the status `error`, and the player stops. In two of our emulator runs, that happened 71 and 83 seconds after opening the match. The screen kept showing a live score over a dead video, and the app hadn't crashed, so a crash report would never tell you. In Measure, look for the handled error `player error: …` in the same sessions as the rebuffers.

**`js.stall` shows the second problem.** Each of those polls replaced the whole match object in React state, so the Watch screen re-rendered everything: every commentary row in a `ScrollView`, the scorecards and the score projection. In the web build under 6× CPU throttling, that blocked the JavaScript thread 30 times in 30 seconds, for up to 210 ms. On a mid-range Android phone running Hermes, expect worse.

### The code

```ts
// 1.0.0: src/live/useLiveMatch.ts
const timer = setInterval(() => refresh(), 1000);   // whatever happened to the last request
// ...
const next = await api.live(id, session);            // the whole match, every time
setMatch(next);                                       // and re-render the whole screen
```

Three mistakes, each reasonable on its own:

1. `setInterval` doesn't wait for the last request. When the API slows down, requests overlap.
2. Every request downloads the whole match: commentary for every ball of both innings, scorecards, squads. It grows with every ball.
3. Every response replaces the whole state, so every component re-renders, including 200+ commentary rows.

On a quiet day none of this shows. The API answers in 200 ms, the connection is fast, and the simulator's 1.0.0 viewer doesn't rebuffer once.

## The fix, shipped as an Expo update

**Ask only for what changed, one request at a time, when the server says.** `ScorePoller` schedules the next request only after the last one finished. It asks only for balls after the last one it has, and waits as long as the server's `pollAfterMs` says, which is longer when the server is busy:

```ts
const delta = await this.fetchDelta(this.since);         // GET /score?since=219: about 1 KB
if (delta.balls.length > 0) this.since = delta.balls.at(-1).seq;
this.onDelta(delta);
this.schedule(Math.max(1000, delta.pollAfterMs || 2000)); // the server decides
```

After a failure it waits 2, 4, 8 seconds and so on, up to 30. It stops while the app is in the background. If the viewer comes back after missing more balls than the server sends at once, the app loads the whole match one more time and carries on from there.

**Render only what changed.** The commentary is a virtualized `FlatList` of memoized rows. A ball never changes once it's bowled, so each row renders once. The score overlay is memoized, and the projection, scorecards and win chart are recomputed only when a new ball arrives, and only while their tab is open.

**Ship it over the air.** The fix is JavaScript only, so it goes out as an Expo update and reaches viewers the next time they open the app. The app version stays 1.0.0. Export it with source maps, publish it, and upload each platform's source map to Measure, so a crash in the update gets a readable stack trace:

```bash
git checkout boundary/ota-1
npx expo export --source-maps
npx eas-cli@latest update --skip-bundler --branch production --message "Stop the score overlay starving the video"
node_modules/@measuresh/react-native/scripts/upload_patch.sh \
  --api_key "$MEASURE_ANDROID_API_KEY" --api_url "$MEASURE_ANDROID_API_URL" \
  --path_to_sourcemap dist/_expo/static/js/android/<bundle>.hbc.map \
  --patch_version "Stop the score overlay starving the video"
```

Run the upload again for iOS with the iOS key and source map. There's no patch ID to copy: the Metro wrapper wrote it into the source map, and the script reads it from there.

Measure's React Native SDK also adds `expo_update_id` and `expo_runtime_version` to every span and event from the JavaScript side, so there's no code to write to tell patched viewers from unpatched ones.

### What changed

The simulator in `tools/network-sim.ts` runs two viewers side by side against the same server, each with an HLS player model and its own 1.6 Mbps budget. One polls like 1.0.0, and the other uses the real `ScorePoller`:

| 90 seconds | Rebuffers | Time stalled | Score data | Most score requests at once |
| --- | --- | --- | --- | --- |
| 1.0.0, spike (run 1) | 18 | 5.4 s | 6,875 KB | 5 |
| 1.0.0, spike (run 2) | 22 | 8.7 s | 7,276 KB | 5 |
| Fix, spike (both runs) | 0 | 0 s | 85–90 KB | 1 |
| 1.0.0, quiet day | 0 | 0 s | 6,875 KB | 1 |

The simulator's player skips ahead when it falls too far behind. The real one on Android gives up. This is the app on an Android 14 emulator, about 4 minutes in the same spike, three runs of each version:

| | Video segments received | Took longer to arrive than to play | Video at the end |
| --- | --- | --- | --- |
| 1.0.0 | 31, 37 and 31 | 23, 22 and 21 | Stopped, every time |
| Fix | 107, 117 and 118 | 0, 0 and 0 | Still playing, every time |

And the JavaScript thread, measured in the web build under Chrome's 6× CPU throttle, 30 seconds on the Watch screen:

| | Stalls of 30 ms or more | Longest | Total blocked |
| --- | --- | --- | --- |
| 1.0.0 | 30 | 169–210 ms | 3.4–3.8 s |
| Fix | 2 | 45–55 ms | about 0.1 s |

In Measure, filter by `expo_update_id` and compare:

- **`playback.rebuffer` spans during `death` and `final_over`** should drop, and `score_requests_in_flight` on the ones left should be 0 or 1.
- **`player error: …`** should drop with them.
- **`stream_health`** should show a few dozen KB of score data per window, not megabytes.
- **`js.stall` spans** should mostly disappear from the Watch screen.

<!-- TODO: screenshot comparing playback.rebuffer counts before and after the update -->

## What this demo can't tell you

- **Real networks.** The spike is simulated by the mock server: a fixed 1.6 Mbps per viewer and a slower API. A real crowd behaves less neatly, and adaptive bitrate would step the video down instead of stalling as often.
- **A player that recovers by itself.** The fix removes the cause, but a viewer on a bad enough connection can still fall out of the live window, and Boundary doesn't reload the stream when that happens. In a real app, reload at the live edge after a player error.
- **Real phones.** The video numbers come from a simulator and an emulator. The JS stall numbers come from the web build under CPU throttling, not from Hermes on Android. Use Measure's device filters to see what your viewers' phones do.
- **The player itself.** Rebuffers caused inside the player SDK, such as a bad ABR decision, show up in Boundary's spans as stalls without a cause. Measure doesn't instrument the player, by design.

## What to take away

- **A rebuffer isn't always the CDN.** On a phone, your app's own API calls share the same connection as the video. Record how many were in flight when playback stopped.
- **Poll like you're one of millions.** One request at a time, only what changed, and let the server set the pace. Your API's worst minute is your viewers' best moment.
- **Watch the JavaScript thread.** A frozen UI with a healthy main thread is invisible to ANR and hang detection. A 100 ms timer finds it.
- **Ship JavaScript fixes over the air, and let Measure tell the builds apart.** The Expo update ID and the patch ID come with every event, and the patch's source map makes its crashes readable.

Measure.sh is open source and you can host it yourself. Start with the [docs](https://measure.sh/docs) or the [GitHub repo](https://github.com/measure-sh/measure). The code for this post is in [measure-sample-scenarios](https://github.com/Studio1-OSS/measure-sample-scenarios/tree/main/boundary-live-stream-rn).
