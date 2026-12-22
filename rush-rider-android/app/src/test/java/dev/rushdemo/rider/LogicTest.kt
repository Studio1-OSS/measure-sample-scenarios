package dev.rushdemo.rider

import android.app.ActivityManager.RunningAppProcessInfo
import android.app.ApplicationExitInfo
import dev.rushdemo.rider.data.ApiException
import dev.rushdemo.rider.data.Step
import dev.rushdemo.rider.data.formatRupees
import dev.rushdemo.rider.location.LocationGaps
import dev.rushdemo.rider.telemetry.ExitReasons
import dev.rushdemo.rider.telemetry.errorCategory
import dev.rushdemo.rider.ui.handoverSeconds
import java.io.IOException
import java.net.SocketTimeoutException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LocationGapsTest {
    private val gaps = LocationGaps(thresholdMs = 120_000)
    private val online = 1_000_000L

    @Test fun `fixes a minute apart are not a gap`() {
        assertNull(gaps.check(lastFixAt = online + 60_000, fixAt = online + 120_000, firstFixSinceServiceStart = false, onlineSince = online))
    }

    @Test fun `a long silence while the service was running is a missing fix`() {
        val gap = gaps.check(online + 10_000, online + 400_000, firstFixSinceServiceStart = false, onlineSince = online)
        assertEquals(LocationGaps.Gap(390, "no_fix"), gap)
    }

    @Test fun `a gap ended by a restarted service means the process died`() {
        val gap = gaps.check(online + 10_000, online + 910_000, firstFixSinceServiceStart = true, onlineSince = online)
        assertEquals(LocationGaps.Gap(900, "process_restarted"), gap)
    }

    @Test fun `time before going online doesn't count`() {
        // The last fix was from yesterday's shift; the rider went online a minute ago.
        assertNull(gaps.check(lastFixAt = 5_000, fixAt = online + 60_000, firstFixSinceServiceStart = true, onlineSince = online))
    }
}

class ExitReasonsTest {
    private val now = 10 * 60_000L

    @Test fun `reports a low-memory kill with how much memory the app held`() {
        val kill = ExitReasons.kill(ApplicationExitInfo.REASON_LOW_MEMORY, RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE,
            pssKb = 312_000, rssKb = 401_000, timestamp = 4 * 60_000L, now = now)
        assertEquals(ExitReasons.Kill("low_memory", "foreground_service", 304, 391, 6), kill)
    }

    @Test fun `leaves crashes and ANRs to Measure`() {
        for (reason in listOf(ApplicationExitInfo.REASON_CRASH, ApplicationExitInfo.REASON_CRASH_NATIVE, ApplicationExitInfo.REASON_ANR)) {
            assertNull(ExitReasons.kill(reason, 100, 0, 0, 0, now))
        }
    }

    @Test fun `ignores the user swiping the app away`() {
        assertNull(ExitReasons.kill(ApplicationExitInfo.REASON_USER_REQUESTED, 400, 0, 0, 0, now))
    }

    @Test fun `names importance levels`() {
        assertEquals("cached", ExitReasons.importanceName(RunningAppProcessInfo.IMPORTANCE_CACHED))
        assertEquals("foreground", ExitReasons.importanceName(RunningAppProcessInfo.IMPORTANCE_FOREGROUND))
    }
}

class SmallThingsTest {
    @Test fun rupees() {
        assertEquals("₹45", formatRupees(4500))
        assertEquals("₹4,500", formatRupees(450_000))
        assertEquals("₹1,23,456", formatRupees(12_345_600))
    }

    @Test fun steps() {
        assertEquals(Step.AtCustomer, Step.of("picked_up").next)
        assertEquals(Step.Accepted, Step.of("unknown"))
    }

    @Test fun `handover time is left out when the arrival time is unknown`() {
        assertEquals(90L, handoverSeconds(startedAt = 10_000, now = 100_000))
        assertNull(handoverSeconds(startedAt = 0, now = 100_000))
        assertNull(handoverSeconds(startedAt = 200_000, now = 100_000)) // the clock was changed
    }

    @Test fun `error categories`() {
        assertEquals("timeout", errorCategory(SocketTimeoutException("timeout")))
        assertEquals("http_409", errorCategory(ApiException(409, "/x")))
        assertEquals("connection_reset", errorCategory(IOException("Connection reset by peer")))
        assertEquals("connection_reset", errorCategory(IOException("unexpected end of stream on http://10.0.2.2:8795/...")))
    }
}
