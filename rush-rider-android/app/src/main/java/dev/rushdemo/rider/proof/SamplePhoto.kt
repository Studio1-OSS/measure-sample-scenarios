package dev.rushdemo.rider.proof

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import java.io.File
import kotlin.random.Random

/**
 * Writes a photo the size a typical phone camera takes: 4032 x 3024 (12 MP),
 * a few megabytes as JPEG. The Android emulator's camera produces small
 * images, so the debug build offers this instead, to reproduce what riders'
 * phones really send.
 */
object SamplePhoto {
    const val WIDTH = 4032
    const val HEIGHT = 3024

    fun write(file: File, label: String, seed: Int = 7): File {
        val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val random = Random(seed)
        val row = IntArray(WIDTH)
        // A doorway-ish gradient with sensor noise, which is what makes real
        // photos compress poorly.
        for (y in 0 until HEIGHT) {
            for (x in 0 until WIDTH) {
                val base = 90 + (x * 80 / WIDTH) + (y * 60 / HEIGHT)
                val n = random.nextInt(-28, 28)
                row[x] = Color.rgb((base + n).coerceIn(0, 255), (base - 20 + n).coerceIn(0, 255), (base - 45 + n).coerceIn(0, 255))
            }
            bitmap.setPixels(row, 0, WIDTH, 0, y, WIDTH, 1)
        }
        Canvas(bitmap).drawText(label, 200f, 400f, Paint().apply { color = Color.WHITE; textSize = 220f; isAntiAlias = true })
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        bitmap.recycle()
        return file
    }
}
