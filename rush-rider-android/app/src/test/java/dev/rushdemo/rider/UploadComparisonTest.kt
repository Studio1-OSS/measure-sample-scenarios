package dev.rushdemo.rider

import dev.rushdemo.rider.data.RiderApi
import dev.rushdemo.rider.proof.ProofPhotos
import dev.rushdemo.rider.proof.SamplePhoto
import dev.rushdemo.rider.telemetry.errorCategory
import java.io.File
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

/**
 * Uploads a proof photo the 1.0.0 way and the 1.1.0 way, through the app's
 * RiderApi, against the demo server on a weak signal. Skipped unless
 * RIDER_SERVER is set:
 *
 *     node server/rider_server.mjs &
 *     RIDER_SERVER=http://localhost:8795 ./gradlew testDebugUnitTest --tests '*UploadComparison*'
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class UploadComparisonTest {
    @get:Rule val tmp = TemporaryFolder()

    private data class Outcome(val name: String, val photoKb: Long, val uploaded: Boolean, val attempts: Int, val seconds: Long, val failures: List<String>)

    @Test fun `1_0_0 versus 1_1_0 on a weak signal`() = runBlocking {
        val server = System.getenv("RIDER_SERVER")
        assumeTrue("RIDER_SERVER not set", server != null)
        val api = RiderApi(server!!, clientId = "cmp-${System.currentTimeMillis()}", simulateWeakSignal = { true })
        api.setOnline(true)
        val orderId = api.nextOrder().id

        val camera = SamplePhoto.write(tmp.newFile("camera.jpg"), orderId)
        val proof = ProofPhotos.prepare(camera, tmp.newFile("proof.jpg")).file

        // 1.0.0: the full photo, a 30 second limit on the whole call, and the
        // rider tapping Try again twice.
        val old = upload("1.0.0", api, orderId, camera, attempts = 3, backoffMs = 0,
            client = OkHttpClient.Builder().callTimeout(30, TimeUnit.SECONDS).build())
        // 1.1.0: the prepared photo, no whole-call limit, retried like the worker
        // (with shorter waits, to keep the test quick).
        val new = upload("1.1.0", api, orderId, proof, attempts = 5, backoffMs = 2_000, client = RiderApi.defaultClient())

        api.updateStatus(orderId, dev.rushdemo.rider.data.Step.Delivered)

        val report = listOf(old, new).joinToString("\n") {
            "${it.name}: ${it.photoKb} KB photo, ${if (it.uploaded) "uploaded" else "NOT uploaded"} after ${it.attempts} attempt(s), ${it.seconds}s; failures ${it.failures}"
        }
        println(report)
        File("build/upload-comparison.txt").writeText(report + "\n")
    }

    private suspend fun upload(name: String, api: RiderApi, orderId: String, photo: File, attempts: Int, backoffMs: Long, client: OkHttpClient): Outcome {
        val started = System.currentTimeMillis()
        val failures = mutableListOf<String>()
        for (attempt in 1..attempts) {
            val attemptStarted = System.currentTimeMillis()
            try {
                api.uploadProof(orderId, photo, client = client)
                return Outcome(name, photo.length() / 1024, true, attempt, (System.currentTimeMillis() - started) / 1000, failures)
            } catch (e: Exception) {
                failures += "${errorCategory(e)} after ${(System.currentTimeMillis() - attemptStarted) / 1000}s (${e.javaClass.simpleName}: ${e.message?.take(60)})"
                delay(backoffMs * (1L shl (attempt - 1)))
            }
        }
        return Outcome(name, photo.length() / 1024, false, attempts, (System.currentTimeMillis() - started) / 1000, failures)
    }
}
