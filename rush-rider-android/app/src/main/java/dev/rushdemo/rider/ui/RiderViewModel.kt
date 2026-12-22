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
import dev.rushdemo.rider.proof.ProofPhotos
import dev.rushdemo.rider.proof.ProofUploadWorker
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
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import sh.measure.android.tracing.Span

data class ProofUi(
    val photo: File? = null,
    /** Kept here because the file is deleted once it has uploaded. */
    val photoBytes: Long = 0,
    val preview: Bitmap? = null,
    val preparing: Boolean = false,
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
 * the order being delivered, with a `proof.prepare` child span. The photo
 * uploads in the background (`ProofUploadWorker`), one `proof.upload` span per
 * attempt.
 *
 * 1.1.0: the photo is shrunk off the main thread before anything else
 * happens, and the rider no longer waits for the upload to deliver.
 */
class RiderViewModel(app: Application) : AndroidViewModel(app) {
    private val api: RiderApi = (app as RiderApp).api
    private val shift = Shift(app)
    private val _state = MutableStateFlow(RiderUi(online = shift.online))
    val state: StateFlow<RiderUi> = _state

    private var offers: Job? = null
    private var handover: Span? = null

    init {
        refresh()
        if (shift.online) {
            // Still on shift after the app was killed: carry on tracking.
            LocationService.start(app)
            watchForOrders()
        }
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
                shift.handoverStartedAt = System.currentTimeMillis()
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

    /**
     * The camera app saved the photo. Shrink it off the main thread, show the
     * small version, and hand it to the background uploader.
     */
    fun onPhotoTaken(photo: File) = viewModelScope.launch {
        // Android may have killed the app while the camera was open. Then the
        // order is still loading when the photo arrives, so wait for it.
        val order = withTimeoutOrNull(15_000) { state.mapNotNull { it.order }.first() }
        if (order == null) {
            _state.update { it.copy(message = "Couldn't load the order for that photo. Take it again.") }
            return@launch
        }
        _state.update { it.copy(proof = ProofUi(preparing = true)) }
        val prepare = Telemetry.span("proof.prepare", handover)
        try {
            val (prepared, preview) = withContext(Dispatchers.Default) {
                val dest = File(getApplication<Application>().filesDir, "proof-${order.id}.jpg")
                val prepared = ProofPhotos.prepare(photo, dest)
                photo.delete()
                prepared to BitmapFactory.decodeFile(prepared.file.path)
            }
            prepare.ok(mapOf(
                "width" to prepared.width, "height" to prepared.height,
                "original_kb" to prepared.originalKb, "photo_kb" to prepared.kb,
            ))
            _state.update { it.copy(proof = ProofUi(photo = prepared.file, photoBytes = prepared.file.length(), preview = preview)) }
            ProofUploadWorker.enqueue(getApplication(), order.id, prepared.file)
        } catch (e: Exception) {
            prepare.failed(mapOf("error_category" to errorCategory(e)))
            Telemetry.error(e, mapOf("step" to "proof_prepare"))
            _state.update { it.copy(proof = ProofUi(error = "Couldn't use that photo. Take it again.")) }
        }
    }

    /**
     * Delivered as soon as there's a photo. If it hasn't uploaded yet, the
     * order is delivered with its proof pending, and the upload carries on in
     * the background.
     */
    fun markDelivered(uploaded: Boolean) = viewModelScope.launch {
        val s = _state.value
        val order = s.order ?: return@launch
        if (s.proof.photo == null) return@launch
        val proof = if (uploaded) "uploaded" else "pending"
        runCatching { api.updateStatus(order.id, Step.Delivered, proofPending = !uploaded) }.onSuccess {
            handover?.ok(mapOf("proof" to proof))
            Telemetry.event("delivery_completed", buildMap {
                put("order_id", order.id)
                put("proof", proof)
                handoverSeconds(shift.handoverStartedAt)?.let { put("handover_seconds", it) }
            })
            handover = null
            shift.handoverStartedAt = 0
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

    fun preciseLocationNeeded() =
        _state.update { it.copy(message = "Allow precise location to go online. Customers follow you on the map.") }

    fun dismissMessage() = _state.update { it.copy(message = null) }
}

/** How long the rider was with the customer, or null if we don't know when they arrived. */
fun handoverSeconds(startedAt: Long, now: Long = System.currentTimeMillis()): Long? =
    if (startedAt in 1..now) (now - startedAt) / 1000 else null
