package app.tinystride.phone

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException

/** Files that go out through the share sheet, and files the person opens. */
object Files {
    private fun folder(context: Context, name: String) = File(context.cacheDir, name).apply { mkdirs() }

    /** Shared copies are kept for a day at most, so the app they were sent to has time to read them. */
    fun clearOld(context: Context) {
        val dayAgo = System.currentTimeMillis() - 86_400_000
        File(context.cacheDir, "share").listFiles()?.forEach { if (it.lastModified() < dayAgo) it.delete() }
    }

    /** A new file to share, in place of the last one. */
    fun shareFile(context: Context, name: String): File {
        val folder = folder(context, "share")
        folder.listFiles()?.forEach { it.delete() }
        return File(folder, name)
    }

    /** Where the camera puts the photo. It's removed as soon as it has been read. */
    fun photo(context: Context): File = File(folder(context, "photo"), "pack.jpg")

    fun clearPhotos(context: Context) { photo(context).delete() }

    fun uri(context: Context, file: File): Uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)

    /** Opens the share sheet (WhatsApp, Drive, mail and so on) with the file. */
    fun share(context: Context, file: File, type: String) {
        val uri = uri(context, file)
        val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = android.content.ClipData.newRawUri(file.name, uri)
        context.startActivity(Intent.createChooser(send, null))
    }

    /** The file's bytes, up to one more than [limit], so a too big file is noticed without reading it all. */
    fun read(context: Context, uri: Uri, limit: Int): ByteArray {
        val stream = context.contentResolver.openInputStream(uri) ?: throw IOException("No file")
        return stream.use { it.readNBytes(limit + 1) }
    }

    fun write(context: Context, uri: Uri, text: String) {
        val stream = context.contentResolver.openOutputStream(uri, "wt") ?: throw IOException("No file")
        stream.use { it.write(text.toByteArray()) }
    }
}
