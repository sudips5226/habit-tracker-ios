package app.tinystride.phone

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import app.tinystride.core.PackReader
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Reads the text on a photo of a medicine pack, on this phone, with a text recognition model
 * that is part of the app. Nothing is sent anywhere and the photo isn't kept.
 */
object PackScanner {
    /** The photo, turned upright and small enough to read quickly. Null when it can't be opened. */
    suspend fun open(context: Context, uri: Uri): Bitmap? = withContext(Dispatchers.IO) {
        try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val longest = maxOf(info.size.width, info.size.height)
                if (longest > 2400) {
                    val scale = 2400.0 / longest
                    decoder.setTargetSize((info.size.width * scale).toInt().coerceAtLeast(1), (info.size.height * scale).toInt().coerceAtLeast(1))
                }
            }
        } catch (e: IOException) { null } catch (e: IllegalArgumentException) { null } catch (e: SecurityException) { null }
    }

    suspend fun read(photo: Bitmap): PackReader.Reading = PackReader.read(lines(photo))

    private suspend fun lines(photo: Bitmap): List<PackReader.Line> {
        val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        return try {
            reader.process(InputImage.fromBitmap(photo, 0)).wait().textBlocks.flatMap { it.lines }
                .filter { it.confidence > 0.3f }
                .map { PackReader.Line(it.text, (it.boundingBox?.height() ?: 0).toDouble() / photo.height) }
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            emptyList()
        } finally {
            reader.close()
        }
    }
}
