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

@Composable
fun ProofScreen(
    state: RiderUi,
    showSamplePhoto: Boolean,
    onTakePhoto: () -> Unit,
    onSamplePhoto: () -> Unit,
    onRetry: () -> Unit,
    onDelivered: () -> Unit,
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
            if (preview != null) {
                Image(preview.asImageBitmap(), "Proof of delivery", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
                Text("No photo yet", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (proof.photo == null) {
            Button(onClick = onTakePhoto, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) { Text("Take photo", fontWeight = FontWeight.Bold) }
            if (showSamplePhoto) SecondaryButton("Use 12 MP test photo (emulator)", onSamplePhoto, enabled = !state.busy)
        }
        if (proof.uploading || proof.uploaded || proof.total > 0) {
            val fraction = if (proof.total > 0) proof.sent.toFloat() / proof.total else 0f
            LinearProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth())
            Text(
                when {
                    proof.uploaded -> "Photo uploaded (${mb(proof.total)})"
                    proof.uploading -> "Uploading photo… ${mb(proof.sent)} of ${mb(proof.total)}"
                    else -> "${mb(proof.sent)} of ${mb(proof.total)} sent"
                },
                style = MaterialTheme.typography.bodySmall,
            )
        }
        proof.error?.let { error ->
            Text(error, color = MaterialTheme.colorScheme.error)
            SecondaryButton("Try again (attempt ${proof.attempts + 1})", onRetry)
        }
        Button(onClick = onDelivered, enabled = proof.uploaded, modifier = Modifier.fillMaxWidth()) {
            Text("Mark delivered", fontWeight = FontWeight.Bold)
        }
        if (proof.photo != null && !proof.uploaded) {
            Text("You can mark the order delivered once the photo has uploaded.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

fun mb(bytes: Long): String = String.format(Locale.US, "%.1f MB", bytes / 1_048_576.0)
