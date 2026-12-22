package dev.rushdemo.rider.location

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import dev.rushdemo.rider.MainActivity
import dev.rushdemo.rider.RiderApp
import dev.rushdemo.rider.data.LocationFix
import dev.rushdemo.rider.telemetry.Telemetry
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Shares the rider's location while they're online, so customers see the
 * rider move on their map. A foreground service of type `location`, with a
 * notification, so Android keeps it running with the screen off.
 *
 * Fixes are sent in batches every 30 seconds. A long gap between fixes while
 * online is reported as a `location_gap` event.
 */
class LocationService : LifecycleService() {
    private val pending = mutableListOf<LocationFix>()
    private var firstFix = true
    private val gaps = LocationGaps()

    private val listener = LocationListener { location: Location -> onFix(location) }

    override fun onCreate() {
        super.onCreate()
        // After a kill, Android restarts this service without the app. The
        // rider may have taken the permission away since, or Android may not
        // allow a location service to start from the background. Neither is
        // worth a crash: say so and stop. The app starts the service again
        // when the rider opens it.
        if (!canTrack(this)) return giveUp("no_permission")
        ensureChannel(this)
        try {
            ServiceCompat.startForeground(
                this, NOTIFICATION_ID, notification(this),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } catch (e: SecurityException) {
            return giveUp("start_not_allowed")
        } catch (e: IllegalStateException) { // ForegroundServiceStartNotAllowedException
            return giveUp("start_not_allowed")
        }
        requestUpdates()
        lifecycleScope.launch {
            while (isActive) {
                delay(30_000)
                flush()
            }
        }
    }

    private fun giveUp(reason: String) {
        Telemetry.event("tracking_stopped", mapOf("reason" to reason))
        stopSelf()
    }

    @SuppressLint("MissingPermission") // checked in onCreate
    private fun requestUpdates() {
        val lm = getSystemService(LocationManager::class.java)
        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            if (lm.isProviderEnabled(provider)) {
                // No minimum distance. With one, a rider waiting at a
                // restaurant gets no fixes, and that looks like a gap.
                lm.requestLocationUpdates(provider, 10_000L, 0f, listener, Looper.getMainLooper())
            }
        }
    }

    private fun onFix(location: Location) {
        val shift = Shift(this)
        val now = System.currentTimeMillis()
        gaps.check(shift.lastFixAt, now, firstFix, shift.onlineSince)?.let { gap ->
            Telemetry.event("location_gap", mapOf("gap_seconds" to gap.seconds, "cause" to gap.cause))
        }
        firstFix = false
        shift.lastFixAt = now
        synchronized(pending) {
            pending += LocationFix(location.latitude, location.longitude, location.accuracy, now)
        }
    }

    private suspend fun flush() {
        val batch = synchronized(pending) { pending.toList().also { pending.clear() } }
        if (batch.isEmpty()) return
        runCatching { (application as RiderApp).api.sendLocations(batch) }
            .onFailure { synchronized(pending) { pending.addAll(0, batch) } }
    }

    override fun onDestroy() {
        getSystemService(LocationManager::class.java).removeUpdates(listener)
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "shift"
        private const val NOTIFICATION_ID = 1

        /** The map needs the precise location, not the approximate one. */
        fun canTrack(context: Context): Boolean =
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

        /** Call while the app is on screen. */
        fun start(context: Context) {
            if (!canTrack(context)) return
            ContextCompat.startForegroundService(context, Intent(context, LocationService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, LocationService::class.java))
        }

        private fun ensureChannel(context: Context) {
            val nm = context.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "On shift", NotificationManager.IMPORTANCE_LOW))
        }

        private fun notification(context: Context): Notification {
            val open = PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
            )
            return NotificationCompat.Builder(context, CHANNEL)
                .setContentTitle("You're online")
                .setContentText("Sharing your location with customers while you deliver.")
                .setSmallIcon(android.R.drawable.ic_menu_mylocation)
                .setOngoing(true)
                .setContentIntent(open)
                .build()
        }
    }
}

/** The rider's shift, kept across process restarts. */
class Shift(context: Context) {
    private val prefs = context.getSharedPreferences("shift", Context.MODE_PRIVATE)

    var online: Boolean
        get() = prefs.getBoolean("online", false)
        set(value) {
            prefs.edit().putBoolean("online", value)
                .putLong("online_since", if (value) System.currentTimeMillis() else 0)
                .apply()
        }

    val onlineSince: Long get() = prefs.getLong("online_since", 0)

    var lastFixAt: Long
        get() = prefs.getLong("last_fix_at", 0)
        set(value) = prefs.edit().putLong("last_fix_at", value).apply()

    /** When the rider reached the current customer, or 0. */
    var handoverStartedAt: Long
        get() = prefs.getLong("handover_started_at", 0)
        set(value) = prefs.edit().putLong("handover_started_at", value).apply()

    var simulateWeakSignal: Boolean
        get() = prefs.getBoolean("simulate_weak_signal", false)
        set(value) = prefs.edit().putBoolean("simulate_weak_signal", value).apply()
}
