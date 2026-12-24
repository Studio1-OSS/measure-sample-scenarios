package dev.rushdemo.rider

import android.graphics.BitmapFactory
import dev.rushdemo.rider.proof.ProofPhotos
import dev.rushdemo.rider.proof.SamplePhoto
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

/** Real JPEG encoding and decoding, through Robolectric's native graphics. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ProofPhotosTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun `a 12 MP photo becomes a small proof photo`() {
        val original = SamplePhoto.write(tmp.newFile("camera.jpg"), "ord_1001")
        val prepared = ProofPhotos.prepare(original, tmp.newFile("proof.jpg"))

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(prepared.file.path, bounds)
        assertEquals(1600, bounds.outWidth)
        assertEquals(1200, bounds.outHeight)
        assertTrue("original is ${prepared.originalKb} KB", prepared.originalKb > 2_000)
        assertTrue("proof is ${prepared.kb} KB", prepared.kb < 600)
        File("build/proof-sizes.txt").writeText("original ${SamplePhoto.WIDTH}x${SamplePhoto.HEIGHT} ${prepared.originalKb} KB -> proof ${prepared.width}x${prepared.height} ${prepared.kb} KB\n")
    }

    @Test fun `small photos are left at their size`() {
        assertEquals(800 to 600, ProofPhotos.fit(800, 600, 1600))
        assertEquals(1600 to 1200, ProofPhotos.fit(4032, 3024, 1600))
        assertEquals(1200 to 1600, ProofPhotos.fit(3024, 4032, 1600))
    }

    @Test fun `decodes at the largest power of two that stays above the target`() {
        assertEquals(2, ProofPhotos.sampleSizeFor(4032, 3024, 1600)) // 2016 px, then scaled to 1600
        assertEquals(1, ProofPhotos.sampleSizeFor(1920, 1080, 1600))
        assertEquals(4, ProofPhotos.sampleSizeFor(8000, 6000, 1600))
    }
}
