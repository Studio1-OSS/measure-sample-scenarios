package dev.rushdemo.rider.ui

import android.app.Application
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.rushdemo.rider.RiderApp
import dev.rushdemo.rider.data.CompletedDelivery
import dev.rushdemo.rider.data.Order
import dev.rushdemo.rider.data.Rider
import dev.rushdemo.rider.data.RiderApi
import dev.rushdemo.rider.data.Step
import dev.rushdemo.rider.location.LocationService
import dev.rushdemo.rider.location.Shift
import dev.rushdemo.rider.proof.SamplePhoto
import dev.rushdemo.rider.telemetry.Telemetry
import dev.rushdemo.rider.telemetry.Telemetry.failed
import dev.rushdemo.rider.telemetry.Telemetry.ok
import dev.rushdemo.rider.telemetry.errorCategory
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import sh.measure.android.tracing.Span

data class ProofUi(
    val photo: File? = null,
    val preview: Bitmap? = null,
    val uploading: Boolean = false,
    val sent: Long = 0,
    val total: Long = 0,
    val uploaded: Boolean = false,
    val attempts: Int = 0,
    val error: String? = null,
)

data class RiderUi(
    val rider: Rider? = null,
    val online: Boolean = false,
    val order: Order? = null,
    val step: Step = Step.Accepted,
    val proof: ProofUi = ProofUi(),
    val earnings: List<CompletedDelivery> = emptyList(),
    val message: String? = null,
    val busy: Boolean = false,
)

/**
 * The rider's shift: going online, the order on offer, moving it through
 * pickup and drop, and the proof-of-delivery photo.
 *
 * Traced in Measure as `delivery.handover`, from arriving at the customer to
 * the order being delivered, with child spans `proof.prepare` and one
 * `proof.upload` per attempt.
 */
class RiderViewModel(app: Application) : AndroidViewModel(app) {
    private val api: RiderApi = (app as RiderApp).api
    private val shift = Shift(app)
    private val _state = MutableStateFlow(RiderUi(online = shift.online))
    val state: StateFlow<RiderUi> = _state

    private var offers: Job? = null
    private var handover: Span? = null
    private var handoverStartedAt = 0L

    init {
        refresh()
        if (shift.online) watchForOrders()
    }

    fun refresh() = viewModelScope.launch {
        runCatching { api.rider() }.onSuccess { rider -> _state.update { it.copy(rider = rider) } }
        runCatching { api.earnings() }.onSuccess { e -> _state.update { it.copy(earnings = e.deliveries) } }
    }

    fun setOnline(online: Boolean) = viewModelScope.launch {
        _state.update { it.copy(busy = true) }
        runCatching { api.setOnline(online) }
            .onSuccess {
                shift.online = online
                _state.update { it.copy(online = online, busy = false, message = null) }
                if (online) {
                    LocationService.start(getApplication())
                    watchForOrders()
                } else {
                    LocationService.stop(getApplication())
                    offers?.cancel()
                    _state.update { it.copy(order = null) }
                }
            }
            .onFailure { e -> _state.update { it.copy(busy = false, message = "Couldn't change your status: ${errorCategory(e)}") } }
    }

    /** While online with no order, checks for one every 5 seconds. */
    private fun watchForOrders() {
        offers?.cancel()
        offers = viewModelScope.launch {
            while (isActive && _state.value.order == null) {
                runCatching { api.nextOrder() }.onSuccess { order ->
                    _state.update { it.copy(order = order, step = Step.of(order.status), proof = ProofUi()) }
                }
                delay(5_000)
            }
        }
    }

    fun accept() = viewModelScope.launch {
        val order = _state.value.order ?: return@launch
        runCatching { api.accept(order.id) }.onSuccess { o -> _state.update { it.copy(order = o, step = Step.of(o.status)) } }
    }

    /** The main button on the order screen: the next step of the order. */
    fun advance() = viewModelScope.launch {
        val s = _state.value
        val order = s.order ?: return@launch
        val next = s.step.next ?: return@launch
        if (next == Step.Delivered) return@launch
        runCatching { api.updateStatus(order.id, next) }.onSuccess { o ->
            if (next == Step.AtCustomer) {
                handoverStartedAt = System.currentTimeMillis()
                handover = Telemetry.span("delivery.handover", attributes = mapOf("order_id" to o.id))
            }
            _state.update { it.copy(order = o, step = next) }
        }.onFailure { e -> _state.update { it.copy(message = "Couldn't update the order: ${errorCategory(e)}") } }
    }

    /** Debug builds: a 12 MP photo instead of the emulator's camera. */
    fun useSamplePhoto() = viewModelScope.launch {
        val order = _state.value.order ?: return@launch
        _state.update { it.copy(busy = true) }
        val file = withContext(Dispatchers.Default) {
            SamplePhoto.write(File(getApplication<Application>().cacheDir, "proof-${order.id}.jpg"), order.id)
        }
        _state.update { it.copy(busy = false) }
        onPhotoTaken(file)
    }

    /** The camera app saved the photo. Show it and send it. */
    fun onPhotoTaken(photo: File) {
        val prepare = Telemetry.span("proof.prepare", handover)
        // Decode the photo for the preview.
        val preview = BitmapFactory.decodeFile(photo.path)
        prepare.ok(mapOf("width" to preview.width, "height" to preview.height, "photo_kb" to photo.length() / 1024))
        _state.update { it.copy(proof = ProofUi(photo = photo, preview = preview)) }
        uploadProof()
    }

    fun uploadProof() = viewModelScope.launch {
        val order = _state.value.order ?: return@launch
        val photo = _state.value.proof.photo ?: return@launch
        val attempt = _state.value.proof.attempts + 1
        _state.update { it.copy(proof = it.proof.copy(uploading = true, error = null, sent = 0, total = photo.length(), attempts = attempt)) }
        val started = System.currentTimeMillis()
        val span = Telemetry.span("proof.upload", handover, mapOf("photo_kb" to photo.length() / 1024, "attempt" to attempt))
        var sentBytes = 0L
        try {
            api.uploadProof(order.id, photo, Telemetry.traceHeaders(span)) { sent, total ->
                sentBytes = sent
                _state.update { it.copy(proof = it.proof.copy(sent = sent, total = total)) }
            }
            span.ok()
            _state.update { it.copy(proof = it.proof.copy(uploading = false, uploaded = true)) }
        } catch (e: Exception) {
            val category = errorCategory(e)
            span.failed(mapOf("error_category" to category, "sent_kb" to sentBytes / 1024))
            Telemetry.event("proof_upload_failed", mapOf(
                "order_id" to order.id,
                "error_category" to category,
                "attempt" to attempt,
                "photo_kb" to photo.length() / 1024,
                "sent_kb" to sentBytes / 1024,
                "seconds" to (System.currentTimeMillis() - started) / 1000,
            ))
            _state.update { it.copy(proof = it.proof.copy(uploading = false, error = "Photo didn't upload. Check your signal and try again.")) }
        }
    }

    /** Proof is required: the order can't be delivered until the photo is uploaded. */
    fun markDelivered() = viewModelScope.launch {
        val s = _state.value
        val order = s.order ?: return@launch
        if (!s.proof.uploaded) return@launch
        runCatching { api.updateStatus(order.id, Step.Delivered) }.onSuccess {
            handover?.ok(mapOf("proof" to "uploaded", "upload_attempts" to s.proof.attempts))
            Telemetry.event("delivery_completed", mapOf(
                "order_id" to order.id,
                "proof" to "uploaded",
                "handover_seconds" to (System.currentTimeMillis() - handoverStartedAt) / 1000,
            ))
            handover = null
            _state.update { it.copy(order = null, step = Step.Accepted, proof = ProofUi(), message = "Delivered. Nice one!") }
            refresh()
            watchForOrders()
        }.onFailure { e -> _state.update { it.copy(message = "Couldn't complete the order: ${errorCategory(e)}") } }
    }

    fun setSimulateWeakSignal(on: Boolean) {
        shift.simulateWeakSignal = on
        _state.update { it.copy() }
    }

    val simulateWeakSignal: Boolean get() = shift.simulateWeakSignal

    fun dismissMessage() = _state.update { it.copy(message = null) }
}
