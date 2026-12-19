package dev.rushdemo.rider

import android.app.Application
import dev.rushdemo.rider.data.RiderApi
import dev.rushdemo.rider.location.Shift
import dev.rushdemo.rider.telemetry.ExitReasons
import java.util.UUID
import sh.measure.android.Measure
import sh.measure.android.config.MeasureConfig

class RiderApp : Application() {
    lateinit var api: RiderApi
        private set

    override fun onCreate() {
        super.onCreate()
        // Start Measure first, so it sees the launch and early crashes. Debug
        // builds send every session, so the demo always shows up.
        Measure.init(this, MeasureConfig(enableFullCollectionMode = BuildConfig.DEBUG))
        // The rider's ID from the rider platform, not their phone number.
        Measure.setUserId("rdr_4417")

        val shift = Shift(this)
        api = RiderApi(
            baseUrl = BuildConfig.RIDER_API,
            clientId = UUID.randomUUID().toString().take(8),
            simulateWeakSignal = { shift.simulateWeakSignal },
        )
        // How did the last process end? Reports Android's low-memory kills,
        // which Measure doesn't.
        ExitReasons.report(this, wasOnline = shift.online)
    }
}
