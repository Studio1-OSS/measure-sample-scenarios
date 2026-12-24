# Rush Rider: monitoring an Android delivery-partner app with Measure

A native Android app (Kotlin, Jetpack Compose) for the riders who deliver [Rush](../rush-nye-flutter/) orders, monitored with [Measure](https://measure.sh). It goes with the article draft in [ARTICLE.md](ARTICLE.md).

Riders run this app for an 8 to 10 hour shift, on budget Android phones, through basements and lift lobbies with almost no signal. In version 1.0.0, riders got stuck at the door: the proof-of-delivery photo wouldn't upload, so they couldn't mark the order delivered or take the next one. The app also froze when the camera returned, and Android killed it in the background, so customers saw the rider stop moving on the map. Nothing crashed. One cause, the camera's full 12 MP photo, explains all three. Measure shows each one, and 1.1.0 fixes it.

![Rush Rider: shift, new order, proof of delivery and earnings](screenshots/app-tour.png)

| Tag | What it is |
| --- | --- |
| `rider/v1.0.0` | Proof photos don't upload on a weak signal, the app freezes after the camera, and Android kills it on long shifts. |
| `rider/v1.1.0` | The fix: a 220 KB photo prepared off the main thread, uploaded in the background with WorkManager, and delivery that doesn't wait for it. |

## What's in the app

- **Shift:** go online and offline, today's earnings and deliveries, the order on offer, and the current order from pickup to drop.
- **Location:** a foreground service shares the rider's location in batches while they're online.
- **Proof of delivery:** a photo at the door, uploaded to the order. Debug builds can use a 12 MP test photo, since the emulator's camera takes small ones.
- **Earnings** for the day, with each delivery's proof status, and **Profile** with **Report a problem**.

What Measure records:

| | |
| --- | --- |
| Automatic | Crashes, ANRs, app launches, HTTP requests (OkHttp, instrumented by the Measure Gradle plugin), screen views (Navigation), network changes, memory usage, and the network type and generation on every event and span |
| Spans | `delivery.handover` (from arriving at the customer to delivered) with `proof.prepare`; `proof.upload` for each attempt, with the photo size and attempt number |
| Events | `proof_upload_failed`, `proof_uploaded`, `delivery_completed` (proof uploaded or pending), `location_gap`, `tracking_stopped`, and `app_killed` |
| Exit reasons | Measure reports ANRs and native crashes from Android's exit records. `app_killed` adds the low-memory and other kills Measure doesn't report, with the process's memory and importance |
| Bug reports | Shake the phone, or **Profile → Report a problem**. The current order ID goes with the report |

## Run it

You need JDK 17+ and the Android SDK (compile SDK 37.2), or Android Studio, plus Node 18+. Run everything from this folder:

```bash
cd rush-rider-android
```

1. Start the mock server:

   ```bash
   node server/rider_server.mjs
   ```

2. Create an Android app in Measure and add its key and URL to `local.properties` (not committed):

   ```properties
   MEASURE_API_KEY=msrsh_your_api_key
   MEASURE_API_URL=https://your-measure-api-url
   ```

   The emulator reaches the server on `10.0.2.2:8795`. On a phone, add `RIDER_API=http://<your-computer's-LAN-IP>:8795`.

3. Build and install:

   ```bash
   ./gradlew installDebug
   ```

4. To see the bug, run `git checkout rider/v1.0.0` and install it. Then go online, accept an order, step through to the customer, turn on **Profile → Weak signal at drop-offs**, and use the 12 MP test photo. You can also set the emulator's cellular network to EDGE in its extended controls.

## Tests

```bash
./gradlew testDebugUnitTest
```

They include real JPEG compression through Robolectric's native graphics (a 4032 × 3024, 5.5 MB photo becomes 1600 × 1200 and about 220 KB) and rendered screenshots in `app/build/screenshots`. With the server running, two more run against it: a whole shift, and the proof upload done the 1.0.0 way and the 1.1.0 way on a weak signal.

```bash
RIDER_SERVER=http://localhost:8795 ./gradlew testDebugUnitTest
```

## Layout

- `app/src/main/java/dev/rushdemo/rider/proof/`: `ProofPhotos` (shrinks the photo), `ProofUploadWorker` (uploads it) and `SamplePhoto`.
- `.../ui/RiderViewModel.kt`: the shift, the order steps and the `delivery.handover` trace.
- `.../location/`: the foreground location service and `LocationGaps`.
- `.../telemetry/`: span and event helpers, and `ExitReasons`.
- `server/rider_server.mjs`: the mock rider backend, with a weak-signal mode.

The screenshots are rendered from the app's Compose screens in Robolectric. The app has been run on an Android emulator, with the **Android demos** workflow, but not on a real phone.
