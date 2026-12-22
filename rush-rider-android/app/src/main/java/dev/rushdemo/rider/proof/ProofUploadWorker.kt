package dev.rushdemo.rider.proof

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import dev.rushdemo.rider.RiderApp
import dev.rushdemo.rider.telemetry.Telemetry
import dev.rushdemo.rider.telemetry.Telemetry.failed
import dev.rushdemo.rider.telemetry.Telemetry.ok
import dev.rushdemo.rider.telemetry.Telemetry.stopped
import dev.rushdemo.rider.telemetry.errorCategory
import java.io.File
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException

/**
 * Uploads a proof photo in the background, until it gets through.
 *
 * WorkManager keeps the job across the app being closed or killed, waits for
 * a network, and retries with backoff: 10 s, 20 s, 40 s and so on. The rider
 * doesn't wait for any of it: the order is already delivered, with its proof
 * pending.
 *
 * Each attempt is a `proof.upload` span, with the attempt number.
 */
class ProofUploadWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val orderId = inputData.getString(ORDER_ID) ?: return Result.failure()
        val photo = File(inputData.getString(PATH) ?: return Result.failure())
        if (!photo.exists()) return Result.failure()
        val api = (applicationContext as RiderApp).api
        val attempt = runAttemptCount + 1
        val started = System.currentTimeMillis()
        val span = Telemetry.span("proof.upload", attributes = mapOf("order_id" to orderId, "photo_kb" to photo.length() / 1024, "attempt" to attempt))
        var sentBytes = 0L
        val photoKb = photo.length() / 1024
        return try {
            api.uploadProof(orderId, photo, Telemetry.traceHeaders(span)) { sent, total ->
                sentBytes = sent
                setProgressAsync(workDataOf(SENT to sent, TOTAL to total))
            }
            span.ok()
            Telemetry.event("proof_uploaded", mapOf("order_id" to orderId, "attempts" to attempt, "photo_kb" to photoKb))
            photo.delete()
            Result.success()
        } catch (e: CancellationException) {
            // WorkManager stopped the job, for example because the network
            // went away. It runs again later, so it isn't a failed upload.
            span.stopped()
            throw e
        } catch (e: Exception) {
            val category = errorCategory(e)
            span.failed(mapOf("error_category" to category, "sent_kb" to sentBytes / 1024))
            Telemetry.event("proof_upload_failed", mapOf(
                "order_id" to orderId,
                "error_category" to category,
                "attempt" to attempt,
                "photo_kb" to photoKb,
                "sent_kb" to sentBytes / 1024,
                "seconds" to (System.currentTimeMillis() - started) / 1000,
            ))
            if (attempt >= MAX_ATTEMPTS) Result.failure() else Result.retry()
        }
    }

    companion object {
        const val ORDER_ID = "order_id"
        const val PATH = "path"
        const val SENT = "sent"
        const val TOTAL = "total"
        const val MAX_ATTEMPTS = 20

        fun workName(orderId: String) = "proof-$orderId"

        fun enqueue(context: Context, orderId: String, photo: File) {
            val request = OneTimeWorkRequestBuilder<ProofUploadWorker>()
                .setInputData(workDataOf(ORDER_ID to orderId, PATH to photo.path))
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(workName(orderId), ExistingWorkPolicy.KEEP, request)
        }
    }
}
