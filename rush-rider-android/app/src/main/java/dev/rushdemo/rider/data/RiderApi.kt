package dev.rushdemo.rider.data

import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okio.BufferedSink
import okio.source

class ApiException(val code: Int, val path: String) : IOException("HTTP $code from $path")

/**
 * Talks to server/rider_server.mjs. Measure's Gradle plugin instruments
 * OkHttp, so every request shows up in the session timeline with its URL,
 * status and timing. Bodies aren't collected.
 */
class RiderApi(
    private val baseUrl: String,
    private val clientId: String,
    private val client: OkHttpClient = defaultClient(),
    /** Adds `x-sim-network: basement` so the demo server slows uploads down. */
    var simulateWeakSignal: () -> Boolean = { false },
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val jsonType = "application/json".toMediaType()

    suspend fun rider(): Rider = get("/rider")
    suspend fun earnings(): Earnings = get("/earnings")

    suspend fun setOnline(online: Boolean) {
        post<JsonObject>("/shift", """{"online":$online}""")
    }

    /** The next order on offer, or the one the rider is already on. */
    suspend fun nextOrder(): Order = get("/orders/next")
    suspend fun accept(orderId: String): Order = post("/orders/$orderId/accept", "{}")

    suspend fun updateStatus(orderId: String, step: Step, proofPending: Boolean = false): Order =
        post("/orders/$orderId/status", buildString {
            append("""{"status":"${step.wire}"""")
            if (proofPending) append(""","proof":"pending"""")
            append("}")
        })

    suspend fun sendLocations(points: List<LocationFix>) {
        post<JsonObject>("/locations", json.encodeToString(LocationBatch.serializer(), LocationBatch(points)))
    }

    /**
     * Uploads the proof-of-delivery photo. `onProgress` gets bytes sent so far.
     * `headers` carries the traceparent of the span the upload belongs to.
     */
    suspend fun uploadProof(
        orderId: String,
        photo: File,
        headers: Map<String, String> = emptyMap(),
        client: OkHttpClient = this.client,
        onProgress: (sent: Long, total: Long) -> Unit = { _, _ -> },
    ) = withContext(Dispatchers.IO) {
        val body = ProgressBody(photo, onProgress)
        val request = Request.Builder()
            .url("$baseUrl/orders/$orderId/proof")
            .put(body)
            .apply { commonHeaders().forEach { (k, v) -> header(k, v) } }
            .apply { headers.forEach { (k, v) -> header(k, v) } }
            .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw ApiException(response.code, "/orders/$orderId/proof")
        }
    }

    private fun commonHeaders(): Map<String, String> = buildMap {
        put("x-client-id", clientId)
        if (simulateWeakSignal()) put("x-sim-network", "basement")
    }

    private suspend inline fun <reified T> get(path: String): T = call(Request.Builder().url(baseUrl + path).get())

    private suspend inline fun <reified T> post(path: String, body: String): T =
        call(Request.Builder().url(baseUrl + path).post(body.toRequestBody(jsonType)))

    private suspend inline fun <reified T> call(builder: Request.Builder): T = withContext(Dispatchers.IO) {
        commonHeaders().forEach { (k, v) -> builder.header(k, v) }
        val request = builder.build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw ApiException(response.code, request.url.encodedPath)
            json.decodeFromString<T>(response.body.string())
        }
    }

    private class ProgressBody(private val file: File, private val onProgress: (Long, Long) -> Unit) : RequestBody() {
        override fun contentType() = "image/jpeg".toMediaType()
        override fun contentLength() = file.length()
        override fun writeTo(sink: BufferedSink) {
            val total = file.length()
            var sent = 0L
            file.source().use { source ->
                while (true) {
                    val read = source.read(sink.buffer, 16_384)
                    if (read == -1L) break
                    sink.flush()
                    sent += read
                    onProgress(sent, total)
                }
            }
        }
    }

    companion object {
        /**
         * No limit on a whole call: a photo upload on a weak signal can take
         * a minute and still be fine. A connection that stops moving for 30
         * seconds is what counts as failed.
         *
         * 1.0.0 had `callTimeout(30, SECONDS)`, which failed every upload
         * that took longer than 30 seconds, however well it was going.
         */
        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .build()
    }
}
