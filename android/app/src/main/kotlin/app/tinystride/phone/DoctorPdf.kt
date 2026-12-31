package app.tinystride.phone

import android.content.Context
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.StaticLayout
import android.text.TextPaint
import app.tinystride.core.DoctorReport
import java.io.File

/** Draws the summary as an A4 PDF with simple tables, page by page. */
object DoctorPdf {
    private const val pageWidth = 595
    private const val pageHeight = 842
    private const val margin = 40f
    private const val width = pageWidth - 2 * margin

    fun write(context: Context, report: DoctorReport): File {
        val file = Files.shareFile(context, "Tinystride health log.pdf")
        val pdf = PdfDocument()
        try {
            Drawing(pdf).draw(report)
            file.outputStream().use { pdf.writeTo(it) }
        } finally {
            pdf.close()
        }
        return file
    }

    private fun font(size: Float, bold: Boolean = false, grey: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        color = if (grey) Color.DKGRAY else Color.BLACK
        typeface = Typeface.create(Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
    }

    private class Drawing(private val pdf: PdfDocument) {
        private lateinit var page: PdfDocument.Page
        private var number = 0
        private var y = 0f
        private val line = Paint().apply { color = Color.rgb(224, 224, 224) }

        private fun newPage() {
            if (number > 0) pdf.finishPage(page)
            number += 1
            page = pdf.startPage(PdfDocument.PageInfo.Builder(pageWidth, pageHeight, number).create())
            y = margin
        }

        private fun ensure(height: Float) {
            if (y + height > pageHeight - margin - 20) newPage()
        }

        private fun layout(text: String, font: TextPaint, w: Float) =
            StaticLayout.Builder.obtain(text, 0, text.length, font, w.toInt()).build()

        private fun put(text: StaticLayout, x: Float, top: Float) = page.canvas.run {
            save()
            translate(x, top)
            text.draw(this)
            restore()
        }

        private fun text(text: String, font: TextPaint, after: Float) {
            val l = layout(text, font, width)
            ensure(l.height.toFloat())
            put(l, margin, y)
            y += l.height + after
        }

        private fun row(cells: List<String>, font: TextPaint) {
            val column = width / maxOf(cells.size, 1)
            val all = cells.map { layout(it, font, column - 6) }
            val height = (all.maxOfOrNull { it.height } ?: 12) + 4f
            ensure(height)
            all.forEachIndexed { i, l -> put(l, margin + i * column, y) }
            y += height
            page.canvas.drawRect(margin, y - 1, margin + width, y - 0.5f, line)
        }

        fun draw(report: DoctorReport) {
            newPage()
            text(report.title, font(20f, bold = true), 4f)
            text(report.subtitle, font(10f, grey = true), 16f)
            for (table in report.tables) {
                ensure(60f)
                text(table.title, font(14f, bold = true), 4f)
                table.note?.let { text(it, font(8.5f, grey = true), 6f) }
                row(table.columns, font(10f, bold = true))
                for (r in table.rows) row(r, font(10f))
                y += 16
            }
            text(report.footer, font(8.5f, grey = true), 0f)
            pdf.finishPage(page)
        }
    }
}
