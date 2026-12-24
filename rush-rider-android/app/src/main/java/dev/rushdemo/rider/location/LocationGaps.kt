package dev.rushdemo.rider.location

/**
 * Notices when the rider was online but the app sent no location for a while.
 *
 * A gap means the customer's map showed the rider frozen. It happens when
 * Android killed the app, or the phone had no fix. The first fix after the
 * service starts tells the two apart: if the service had to start again while
 * the rider was online, the process died.
 */
class LocationGaps(private val thresholdMs: Long = 120_000) {
    data class Gap(val seconds: Long, val cause: String)

    /**
     * @param lastFixAt when the last fix was sent, from storage (0 if never)
     * @param fixAt this fix's time
     * @param firstFixSinceServiceStart whether this is the service's first fix
     * @param onlineSince when the rider went online
     */
    fun check(lastFixAt: Long, fixAt: Long, firstFixSinceServiceStart: Boolean, onlineSince: Long): Gap? {
        // Only count time the rider was online.
        val from = maxOf(lastFixAt, onlineSince)
        if (from <= 0) return null
        val gap = fixAt - from
        if (gap < thresholdMs) return null
        val cause = if (firstFixSinceServiceStart && lastFixAt > onlineSince) "process_restarted" else "no_fix"
        return Gap(gap / 1000, cause)
    }
}
