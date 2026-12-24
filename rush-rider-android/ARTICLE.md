---
title: Stuck at the door. Monitoring an Android delivery-partner app with Measure.sh
published: false
description: Delivery riders couldn't mark orders delivered because a proof photo wouldn't upload in a basement. Nothing crashed. How Measure.sh traced one cause behind an upload that never finished, a frozen app and a rider who vanished from the map.
tags: android, kotlin, mobile, observability
cover_image:
---

<!--
DRAFT. Before publishing:
- Run the app on an emulator or phone with your Measure keys and replace each "TODO: screenshot" with a real capture from the dashboard.
- DEV needs uploaded images: replace the relative screenshot paths with the URLs DEV gives you.
- The numbers below come from this repo's tests: real JPEG compression in Robolectric, and uploads against the mock server's simulated weak signal. One run of each version on an Android 14 emulator gave the same result: 1.0.0 failed 3 uploads of 3, 1.1.0 uploaded first time in 5.1 seconds. Re-check them on a real phone.
- "Stuck at the door: what Measure showed" describes what the dashboard should show for this bug. Confirm each point against a real run, and adjust, before publishing.
-->

A delivery rider is paid per order. Every minute they stand at a customer's door waiting for the app is a minute they can't earn, and the next order goes to someone else.

Riders run their app for an 8 to 10 hour shift on budget Android phones. They ride through basements, high-rise lift lobbies and gated societies where the signal drops to one bar. The app has to keep working there, and it has to keep running in the background all shift while the rider has maps, payments and calls open.

I built Rush Rider, the delivery-partner app for the Rush food delivery demo, to show what goes wrong and how [Measure.sh](https://measure.sh) finds it. In version 1.0.0, riders got stuck at the door. Nothing crashed.

All the code is in this repository. `rider/v1.0.0` has the bug and `rider/v1.1.0` fixes it.

## TL;DR

- **One cause, three symptoms.** 1.0.0 handled the camera's full 12 MP photo. Decoding it on the main thread froze the app. Uploading it on a weak signal never finished, so riders couldn't mark orders delivered. And holding it in memory made Android kill the app in the background, so tracking stopped and customers saw the rider freeze on the map.
- **Measure saw most of it without code.** ANRs, memory, network changes, and the network type and generation on every event and span. The app added spans for the photo and upload, and an `app_killed` event from Android's exit records, because Measure doesn't report low-memory kills.
- **The fix is mostly about size.** The photo is shrunk to 1600 px off the main thread: in the tests, 5,582 KB became 222 KB. It uploads in the background with WorkManager, and the rider marks the order delivered without waiting.
- **On the demo server's weak signal,** the 1.0.0 upload failed 3 attempts out of 3, in three runs. The 1.1.0 upload went through on the first attempt every time, in 4 to 5 seconds.

## Built with Kotlin, Compose and Measure.sh

| Part | What it does in Rush Rider |
| --- | --- |
| Kotlin, Jetpack Compose, AGP 9.5, compile SDK 37.2 | Shift, order flow, proof of delivery, earnings, profile |
| Foreground service (type `location`) | Shares the rider's location while online |
| WorkManager | Uploads proof photos in the background (1.1.0) |
| OkHttp 5.3.2, Navigation 2.9.8 | The newest versions the Measure Gradle plugin instruments (see below) |
| Measure Android SDK 0.24.1, Gradle plugin 0.15.0 | Crashes, ANRs, HTTP, screen views, network changes, memory, plus custom spans and events |
| Node mock server | Orders, location batches and proof uploads, with a weak-signal mode |

![Rush Rider: shift, new order, proof of delivery and earnings](screenshots/app-tour.png)

## Setting up Measure on Android

Add the Gradle plugin and the SDK, put the API key and URL in the manifest from `local.properties`, and initialize in `Application.onCreate`:

```kotlin
// app/build.gradle.kts
plugins { id("sh.measure.android.gradle") version "0.15.0" }
dependencies { implementation("sh.measure:measure-android:0.24.1") }
```

```kotlin
class RiderApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Measure.init(this, MeasureConfig(enableFullCollectionMode = BuildConfig.DEBUG))
        // The rider's ID from the rider platform, not their phone number.
        Measure.setUserId("rdr_4417")
        ExitReasons.report(this, wasOnline = Shift(this).online)
    }
}
```

### Check the plugin's version ranges

The Gradle plugin adds Measure to OkHttp and Navigation by rewriting their bytecode at build time. Plugin 0.15.0 does that for OkHttp 4.7.0 to 5.3.2 and Navigation 2.4.0 to 2.9.8. With newer versions it skips them, and the only sign is a line in the build output:

```
[Measure] ASM instrumentation skipped for okhttp3.OkHttpClient - version compatibility check failed
```

No HTTP events would show up, and nothing would say why. Rush Rider pins OkHttp 5.3.2 and Navigation 2.9.8. If you need newer versions, check that line after each dependency update, and add Measure's OkHttp interceptor yourself.

## What a rider app needs from monitoring

| Question | Where the answer comes from |
| --- | --- |
| Did the app freeze? | Measure: ANRs, with the main thread's stack |
| Is the rider on 2G, 3G or 4G when it goes wrong? | Measure: network type and generation, on every event and span |
| Is memory climbing during a shift? | Measure: memory usage over the session. It's collected for 1% of sessions by default, so raise `memoryUsageSessionSamplingRate` while you investigate |
| Did the proof photo upload, and how big was it? | `proof.upload` span per attempt, with `photo_kb`, `attempt` and `error_category` |
| How long did the rider wait at the door? | `delivery.handover` span, from arriving at the customer to delivered |
| Did Android kill the app? | `app_killed` event, from Android's exit records |
| Did the customer's map freeze? | `location_gap` event, when no location was sent for 2 minutes while online |

### Reporting what Measure doesn't: low-memory kills

Measure reads Android's exit records (`ApplicationExitInfo`) and reports ANRs and native crashes from them. It doesn't report a process that Android killed to free memory. For most apps that's fine. For an app that must run all shift, it's the failure that matters most. So Rush Rider reads the exit records itself at the next launch and reports the kills:

```kotlin
val exits = am.getHistoricalProcessExitReasons(null, 0, 10)
exits.filter { it.timestamp > lastSeen }
    .mapNotNull { kill(it.reason, it.importance, it.pss, it.rss, it.timestamp, now) }
    .forEach { k ->
        Telemetry.event("app_killed", mapOf(
            "reason" to k.reason,          // low_memory, excessive_resource_usage, ...
            "importance" to k.importance,  // foreground_service, cached, ...
            "pss_mb" to k.pssMb,           // how much memory the process held
            "minutes_ago" to k.minutesAgo,
            "was_online" to wasOnline,
        ))
    }
```

Crashes and ANRs are left out, because Measure already reports them.

Not every phone can tell Android that a kill was about memory. Where it can't, the same kill is recorded as `signaled`, with the signal number and no cause. So look at both reasons, and at `pss_mb`: a process that held hundreds of megabytes and was `signaled` in the background was very likely killed for memory. (`ActivityManager.isLowMemoryKillReportSupported()` tells you which kind of phone you're on.)

The location service adds the other half: when the first fix after the service starts comes long after the last one sent while online, the process died in between. That's a `location_gap` with `cause: process_restarted`.

For that to mean anything, a rider who isn't moving must still produce fixes. `requestLocationUpdates` takes a minimum distance, and it's tempting to set one to save battery. With 15 metres, a rider waiting ten minutes at a restaurant sends nothing, and every long wait looks like a gap. Rush Rider 1.1.0 asks for a fix every 10 seconds with no minimum distance, and sends them in batches every 30 seconds.

Android may also refuse to start a location service from the background after a kill. Then the service sends `tracking_stopped` and stops, and the app starts it again when the rider opens it.

## Stuck at the door: what Measure showed

Riders' complaints were vague: "the app hangs at the photo", "it keeps saying upload failed", "the customer called asking where I was". None of it crashed. Here's what the sessions showed.

<!-- TODO: screenshot of the session timeline or ANR, with BitmapFactory.decodeFile on the main thread -->

**The app freezing right after the camera returns.** A 4032 × 3024 photo decodes to a 48 MB bitmap, and 1.0.0 does it on the main thread in `RiderViewModel.onPhotoTaken`. On a budget phone that freezes the screen for a second or more. On the slowest phones, with the rider tapping, it's long enough for an ANR, and Measure's ANR report shows the main thread in `BitmapFactory.decodeFile`.

<!-- TODO: screenshot of proof.upload spans with error_category=timeout and photo_kb over 5000 -->

**`proof.upload` spans failing, with a photo in the megabytes.** Filtering `proof.upload` by status error shows `error_category: timeout` and `photo_kb` around 5,500. Measure adds `network_generation` to each span, and the failures cluster on 2G and 3G, which is what you get in a basement. `proof_upload_failed` events show riders trying again and again: `attempt` 2, 3, 4.

<!-- TODO: screenshot of app_killed and location_gap in one session -->

**`app_killed` with `reason: low_memory`, then `location_gap`.** Sessions that start with `app_killed` (`low_memory`, `pss_mb` in the hundreds) are followed by `location_gap` with `cause: process_restarted`. The memory chart in the previous session jumps right after the photo and stays up, because the 48 MB preview bitmap is held in the view model's state until the order is done.

### The code

```kotlin
// 1.0.0: the camera returned. Decode the photo for the preview.
fun onPhotoTaken(photo: File) {
    val preview = BitmapFactory.decodeFile(photo.path)   // 12 MP, on the main thread
    _state.update { it.copy(proof = ProofUi(photo = photo, preview = preview)) }
    uploadProof()                                        // the full 5.5 MB file
}

// 1.0.0: a whole call, upload included, must finish in 30 seconds.
OkHttpClient.Builder().callTimeout(30, TimeUnit.SECONDS).build()

// 1.0.0: the order can't be delivered until the photo has uploaded.
if (!s.proof.uploaded) return
```

Every line looks reasonable on a developer's phone, on office Wi-Fi.

In the repo's comparison test, each 1.0.0 attempt failed after about 10 seconds, with OkHttp's default read timeout. That timer starts once the app has handed the last byte to the network stack, while the server is still receiving the photo at 320 kbps. So the 30-second call limit, and the mock server's dropped connection, never even got a chance. On a real network the timeout that fires first will vary, but a 5.5 MB upload over a weak signal has little hope against either.

## The fix: 1.1.0

**Shrink the photo first, off the main thread.** Decode at a power-of-two reduction, scale to 1600 px on the long side, and save it as JPEG quality 80. The full-size image is never held in memory:

```kotlin
val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
BitmapFactory.decodeFile(source.path, bounds)
val options = BitmapFactory.Options().apply { inSampleSize = sampleSizeFor(bounds.outWidth, bounds.outHeight, 1600) }
val sampled = BitmapFactory.decodeFile(source.path, options)        // 2016 x 1512, not 4032 x 3024
val scaled = Bitmap.createScaledBitmap(sampled, w, h, true)          // 1600 x 1200
scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
```

It runs in `withContext(Dispatchers.Default)`, and the preview uses the small file.

**Upload in the background, until it gets through.** WorkManager waits for a network, retries with exponential backoff, and keeps the job if the app is closed or killed. Each attempt is still a `proof.upload` span:

```kotlin
OneTimeWorkRequestBuilder<ProofUploadWorker>()
    .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
    .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.SECONDS)
```

**Time out on a stall, not on a slow upload.** No limit on the whole call, and 30-second read and write timeouts: a slow upload that keeps moving is fine, one that stops for 30 seconds isn't.

**Don't make the rider wait.** As soon as there's a photo, the rider marks the order delivered with its proof pending, and the server keeps the photo against the order when it arrives. `delivery_completed` records whether the proof was `uploaded` or `pending`.

### What changed

From the tests in this repository:

| | 1.0.0 | 1.1.0 |
| --- | --- | --- |
| Proof photo (4032 × 3024 test photo) | 5,582 KB, 12 MP | 222 KB, 1600 × 1200 |
| Decoded for the preview | 48 MB bitmap, on the main thread | 7.7 MB bitmap, off the main thread |
| Upload on the demo's weak signal (3 runs) | Failed 3 attempts of 3, each a 10 s timeout | Uploaded on the first attempt, 4 to 5 s |
| Rider can deliver | Only after the upload | As soon as there's a photo |

### Checking it in production

Filter by app version and compare 1.0.0 with 1.1.0:

- **ANRs and freezes in `onPhotoTaken`** should disappear.
- **`proof.upload`** should show `photo_kb` around 200 to 300, and far fewer failures. The ones left should succeed on a later attempt, which you can see in `proof_uploaded`'s `attempts`.
- **`delivery.handover`** should get shorter, because the rider no longer waits for the upload.
- **`app_killed` with `low_memory`** and **`location_gap` with `process_restarted`** should drop for riders who took a proof photo.
- **`delivery_completed` with `proof: pending`** tells you how often the background upload is doing its job.

<!-- TODO: screenshot comparing proof_upload_failed by app version -->

## Reproduce it

On an emulator, turn on **Profile → Weak signal at drop-offs**, which makes the mock server read uploads at 320 kbps and drop them 15 to 35 seconds in. Then use **Use 12 MP test photo**, because the emulator's camera takes small photos. You can also set the emulator's cellular network to EDGE in its extended controls.

Without a device, the tests do it:

```bash
node server/rider_server.mjs &
RIDER_SERVER=http://localhost:8795 ./gradlew testDebugUnitTest
```

## What this demo can't tell you

- **Real phones and networks.** The weak signal is simulated by the mock server, and this sample has only been run on an emulator, not on a real phone. Which timeout fires first, and how slow the decode is, depend on the phone and the network.
- **Every Android maker kills apps differently.** Some phones close background apps far more aggressively than stock Android, even with a foreground service. `app_killed` will tell you which ones, by device model.
- **Photo orientation.** Rush Rider doesn't read the camera's EXIF orientation, so some photos may come out rotated. A production app should.

## What to take away

- **Riders' bugs look like network bugs, and often aren't.** The upload failed because the photo was 25 times bigger than it needed to be.
- **Size is a performance feature.** Shrinking the photo fixed the freeze, the upload and the background kills at once.
- **Report the failures your SDK can't see.** Measure catches ANRs and crashes. A low-memory kill is silent, and for an app that must run all shift, it's the one that costs the most. Android's exit records tell you; send them.
- **Never make a worker wait for the network.** Queue the work, let it retry in the background, and let the rider move on.

Measure.sh is open source and you can [host it yourself](https://measure.sh/docs/hosting). Start with the [Android SDK docs](https://measure.sh/docs/getting-started/android) or the [GitHub repo](https://github.com/measure-sh/measure). The code for this post is in [measure-sample-scenarios](https://github.com/Studio1-OSS/measure-sample-scenarios/tree/main/rush-rider-android).
