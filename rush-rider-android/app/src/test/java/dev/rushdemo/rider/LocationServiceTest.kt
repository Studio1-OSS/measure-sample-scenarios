package dev.rushdemo.rider

import android.Manifest
import android.app.Application
import android.location.LocationManager
import androidx.test.core.app.ApplicationProvider
import dev.rushdemo.rider.location.LocationService
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

@RunWith(RobolectricTestRunner::class)
class LocationServiceTest {
    private val app: Application = ApplicationProvider.getApplicationContext()

    /** After a kill, Android restarts the service even if the permission is gone. */
    @Test fun `stops without crashing when it has no location permission`() {
        val service = Robolectric.buildService(LocationService::class.java).create().get()
        assertTrue(shadowOf(service).isStoppedBySelf)
        assertNull(shadowOf(service).lastForegroundNotification)
    }

    @Test fun `asks for fixes even while the rider stands still`() {
        shadowOf(app).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION)
        val manager = app.getSystemService(LocationManager::class.java)
        shadowOf(manager).setProviderEnabled(LocationManager.GPS_PROVIDER, true)
        Robolectric.buildService(LocationService::class.java).create()
        val request = shadowOf(manager).getLocationRequests(LocationManager.GPS_PROVIDER).single()
        assertEquals(0f, request.minUpdateDistanceMeters)
    }

    @Test fun `isn't started without the permission`() {
        LocationService.start(app)
        assertNull(shadowOf(app).nextStartedService)
    }
}
