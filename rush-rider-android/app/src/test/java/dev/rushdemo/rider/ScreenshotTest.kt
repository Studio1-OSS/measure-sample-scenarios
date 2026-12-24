package dev.rushdemo.rider

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import dev.rushdemo.rider.data.CompletedDelivery
import dev.rushdemo.rider.data.Drop
import dev.rushdemo.rider.data.Order
import dev.rushdemo.rider.data.Place
import dev.rushdemo.rider.data.Rider
import dev.rushdemo.rider.data.Step
import dev.rushdemo.rider.data.Today
import dev.rushdemo.rider.proof.ProofPhotos
import dev.rushdemo.rider.proof.SamplePhoto
import dev.rushdemo.rider.ui.EarningsScreen
import dev.rushdemo.rider.ui.ProofScreen
import dev.rushdemo.rider.ui.ProofUi
import dev.rushdemo.rider.ui.RiderTheme
import dev.rushdemo.rider.ui.RiderUi
import dev.rushdemo.rider.ui.ShiftScreen
import dev.rushdemo.rider.ui.UploadStatus
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Renders the main screens to build/screenshots/ for the README. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h892dp-xxhdpi")
class ScreenshotTest {
    @get:Rule val compose = createComposeRule()
    @get:Rule val tmp = TemporaryFolder()

    private val rider = Rider("rdr_4417", "Imran S.", "+91 98450 22117", "KA 03 MJ 9021", "Indiranagar", 4.9, true, null, Today(5, 26_300))
    private val order = Order(
        "ord_1001", "at_customer",
        Place("Firecracker Momos", "100 Feet Road, Indiranagar", 12.97, 77.64),
        Drop("Ananya", "Flat 4B, Lakeview Apartments, 12th Main Road", 12.97, 77.64, "Basement parking, then lift to 4th floor"),
        3, 2.7, 5_900, "none",
    )

    private fun save(name: String) {
        val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
        File("build/screenshots").mkdirs()
        File("build/screenshots/$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test fun shift() {
        compose.setContent { RiderTheme { ShiftScreen(RiderUi(rider, online = true, order = order.copy(status = "picked_up"), step = Step.PickedUp), {}, {}, {}, {}) } }
        save("1-shift")
    }

    @Test fun offer() {
        compose.setContent { RiderTheme { ShiftScreen(RiderUi(rider, online = true, order = order.copy(status = "offered")), {}, {}, {}, {}) } }
        save("2-offer")
    }

    @Test fun proof() {
        val photo = ProofPhotos.prepare(SamplePhoto.write(tmp.newFile("c.jpg"), "ord_1001"), tmp.newFile("p.jpg")).file
        val preview = BitmapFactory.decodeFile(photo.path)
        compose.setContent {
            RiderTheme {
                ProofScreen(
                    RiderUi(rider, online = true, order = order, step = Step.AtCustomer, proof = ProofUi(photo = photo, photoBytes = photo.length(), preview = preview)),
                    UploadStatus("running", sent = photo.length() / 3, total = photo.length(), attempt = 2),
                    showSamplePhoto = false, onTakePhoto = {}, onSamplePhoto = {}, onDelivered = {},
                )
            }
        }
        save("3-proof")
    }

    @Test fun earnings() {
        compose.setContent {
            RiderTheme {
                EarningsScreen(listOf(
                    CompletedDelivery("ord_1001", "Firecracker Momos", 5_900, "2026-12-31T16:42:00Z", "pending"),
                    CompletedDelivery("ord_0999", "Tandoor Theory", 5_600, "2026-12-31T14:10:00Z", "uploaded"),
                    CompletedDelivery("ord_0998", "Dosa District", 4_200, "2026-12-31T13:05:00Z", "uploaded"),
                ))
            }
        }
        save("4-earnings")
    }
}
