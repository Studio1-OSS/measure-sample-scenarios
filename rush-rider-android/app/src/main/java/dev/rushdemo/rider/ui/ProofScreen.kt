package dev.rushdemo.rider.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.util.Locale

/** Where the background upload of the proof photo is. */
data class UploadStatus(val state: String, val sent: Long, val total: Long, val attempt: Int) {
    val done: Boolean get() = state == "succeeded"
}

@Composable
fun ProofScreen(
    state: RiderUi,
    upload: UploadStatus?,
    showSamplePhoto: Boolean,
    onTakePhoto: () -> Unit,
    onSamplePhoto: () -> Unit,
    onDelivered: (uploaded: Boolean) -> Unit,
) {
    val proof = state.proof
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Take a photo of the order at the door, so the customer knows it arrived.",
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Box(
            Modifier.fillMaxWidth().aspectRatio(4f / 3f).clip(RoundedCornerShape(16.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center,
        ) {
            val preview = proof.preview
            when {
                preview != null -> Image(preview.asImageBitmap(), "Proof of delivery", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                proof.preparing -> CircularProgressIndicator()
                else -> Text("No photo yet", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (proof.photo == null && !proof.preparing) {
            Button(onClick = onTakePhoto, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) { Text("Take photo", fontWeight = FontWeight.Bold) }
            if (showSamplePhoto) SecondaryButton("Use 12 MP test photo (emulator)", onSamplePhoto, enabled = !state.busy)
        }
        proof.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        if (proof.photo != null && upload != null) {
            val fraction = if (upload.total > 0) upload.sent.toFloat() / upload.total else 0f
            LinearProgressIndicator(progress = { if (upload.done) 1f else fraction }, modifier = Modifier.fillMaxWidth())
            Text(
                when {
                    upload.done -> "Photo uploaded (${kb(proof.photo.length())})"
                    upload.state == "running" -> "Uploading ${kb(upload.sent)} of ${kb(upload.total)}" + if (upload.attempt > 1) ", attempt ${upload.attempt}" else ""
                    else -> "Waiting for signal to upload, attempt ${upload.attempt + 1}"
                },
                style = MaterialTheme.typography.bodySmall,
            )
        }
        Button(onClick = { onDelivered(upload?.done == true) }, enabled = proof.photo != null, modifier = Modifier.fillMaxWidth()) {
            Text("Mark delivered", fontWeight = FontWeight.Bold)
        }
        if (proof.photo != null && upload?.done != true) {
            Text("You don't need to wait. The photo keeps uploading in the background, even if you close the app.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

fun kb(bytes: Long): String = if (bytes >= 1_048_576) String.format(Locale.US, "%.1f MB", bytes / 1_048_576.0) else "${bytes / 1024} KB"
