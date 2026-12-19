package dev.rushdemo.rider

import dev.rushdemo.rider.data.ApiException
import dev.rushdemo.rider.data.LocationFix
import dev.rushdemo.rider.data.RiderApi
import dev.rushdemo.rider.data.Step
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * Every RiderApi call against the demo server: a whole shift, from going
 * online to a delivered order. Skipped unless RIDER_SERVER is set.
 */
@RunWith(RobolectricTestRunner::class)
class RiderApiTest {
    @Test fun `a whole shift`() = runBlocking {
        val server = System.getenv("RIDER_SERVER")
        assumeTrue("RIDER_SERVER not set", server != null)
        val api = RiderApi(server!!, clientId = "api-test")

        api.setOnline(true)
        assertTrue(api.rider().online)
        // Finish any order another test left with a proof, so this one starts fresh.
        var offered = api.nextOrder()
        while (offered.proof == "uploaded") {
            api.updateStatus(offered.id, Step.Delivered)
            offered = api.nextOrder()
        }
        assertEquals(offered.id, api.accept(offered.id).id)
        var order = offered
        for (step in listOf(Step.AtRestaurant, Step.PickedUp, Step.AtCustomer)) order = api.updateStatus(order.id, step)
        assertEquals("at_customer", order.status)

        // Without a photo, the server only takes a delivery whose proof is pending.
        try {
            api.updateStatus(order.id, Step.Delivered)
            fail("expected proof_required")
        } catch (e: ApiException) {
            assertEquals(409, e.code)
        }
        assertEquals("pending", api.updateStatus(order.id, Step.Delivered, proofPending = true).proof)

        api.sendLocations(listOf(LocationFix(12.97, 77.64, 8f, System.currentTimeMillis())))
        assertTrue(api.earnings().deliveries.any { it.id == order.id && it.proof == "pending" })
        api.setOnline(false)
    }
}
