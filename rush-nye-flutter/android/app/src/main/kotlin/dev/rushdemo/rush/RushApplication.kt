package dev.rushdemo.rush

import android.app.Application
import sh.measure.android.Measure
import sh.measure.android.config.MeasureConfig

class RushApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // The native SDK starts first so it sees crashes and launch timing
        // before the Flutter engine is up. The Dart SDK attaches to it.
        Measure.init(this, MeasureConfig())
    }
}
