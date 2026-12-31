package app.tinystride.core

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs
import kotlin.math.floor

/** Small number formatting that reads the same on every phone and language. */
object Format {
    /** 8000 → "8,000". */
    fun whole(value: Double): String {
        val n = value.rounded().toLong()
        val digits = abs(n).toString().reversed().chunked(3).joinToString(",").reversed()
        return if (n < 0) "-$digits" else digits
    }

    /** 1.5 → "1.5", 2.0 → "2". */
    fun compact(value: Double): String =
        if (value == value.rounded()) value.toLong().toString() else decimals(value, 1)

    /** The exact number cut to [places] decimals, rounding the way C's printf does. */
    fun decimals(value: Double, places: Int): String =
        BigDecimal(value).setScale(places, RoundingMode.HALF_EVEN).toPlainString()

    /** For small spaces: 950 → "950", 5230 → "5.2k", 12400 → "12k". */
    fun compactThousands(value: Double): String {
        val n = maxOf(value, 0.0).rounded()
        if (n < 1000) return n.toLong().toString()
        val k = n / 1000
        return if (k < 10) compact(floor(k * 10) / 10) + "k" else floor(k).toLong().toString() + "k"
    }

    /** One decimal, rounded half up, then without a trailing ".0". */
    fun oneDecimal(value: Double): String = compact((value * 10).rounded() / 10)
}
