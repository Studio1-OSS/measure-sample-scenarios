package dev.rushdemo.rider.proof

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Turns the camera's photo into a proof photo: at most 1600 px on its long
 * side, JPEG quality 80. A 12 MP photo of 3 to 5 MB becomes a few hundred KB,
 * still sharp enough to see the order at the door.
 *
 * Call it off the main thread. It never holds the full-size image in memory:
 * it decodes at a power-of-two reduction first, then scales the rest.
 */
object ProofPhotos {
    const val MAX_SIDE = 1600
    const val QUALITY = 80

    data class Prepared(val file: File, val width: Int, val height: Int, val originalKb: Long, val kb: Long)

    fun prepare(source: File, dest: File, maxSide: Int = MAX_SIDE, quality: Int = QUALITY): Prepared {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        val options = BitmapFactory.Options().apply { inSampleSize = sampleSizeFor(bounds.outWidth, bounds.outHeight, maxSide) }
        val sampled = BitmapFactory.decodeFile(source.path, options)
            ?: throw IllegalArgumentException("not an image: ${source.name}")
        val (w, h) = fit(sampled.width, sampled.height, maxSide)
        val scaled = if (w == sampled.width && h == sampled.height) sampled else Bitmap.createScaledBitmap(sampled, w, h, true)
        dest.outputStream().use { scaled.compress(Bitmap.CompressFormat.JPEG, quality, it) }
        if (scaled !== sampled) scaled.recycle()
        sampled.recycle()
        return Prepared(dest, w, h, source.length() / 1024, dest.length() / 1024)
    }

    /**
     * The largest power of two that keeps the decoded image at least
     * `maxSide` on its long side, so the final scale only shrinks.
     */
    fun sampleSizeFor(width: Int, height: Int, maxSide: Int): Int {
        var sample = 1
        while (max(width, height) / (sample * 2) >= maxSide) sample *= 2
        return sample
    }

    /** The size that fits within `maxSide`, keeping the aspect ratio. */
    fun fit(width: Int, height: Int, maxSide: Int): Pair<Int, Int> {
        val long = max(width, height)
        if (long <= maxSide) return width to height
        val scale = maxSide.toDouble() / long
        return (width * scale).roundToInt() to (height * scale).roundToInt()
    }
}
