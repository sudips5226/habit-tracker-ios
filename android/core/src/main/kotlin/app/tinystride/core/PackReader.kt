package app.tinystride.core

import java.time.LocalDate

/**
 * Turns the text read from a photo of a medicine strip or box into suggestions for a new
 * medicine. Everything is a suggestion that the person checks before saving. The dose and
 * the times are never read from the pack: the person always sets those.
 */
object PackReader {
    /** A line of text and its height in the photo, from 0 to 1. Bigger print is more likely the name. */
    data class Line(val text: String, val height: Double = 0.05)

    data class Reading(
        /** The best guess at the name, or null when nothing looked like one. */
        val name: String?,
        /** Other lines that could be the name, best first. */
        val otherNames: List<String>,
        /** "650 mg", "500 mg + 125 mg"; null unless it's printed clearly. */
        val strength: String?,
        val unit: String?,
        /** The number on the pack, such as 15 for "15 tablets"; null when unclear. */
        val packCount: Int?,
        /** "MM/YYYY", only when it's printed after an expiry word, never the made-on date. */
        val expiry: String?,
        val linesRead: Int,
    ) {
        val isEmpty: Boolean
            get() = name == null && strength == null && unit == null && packCount == null && expiry == null
    }

    fun read(lines: List<Line>, year: Int = LocalDate.now().year): Reading {
        val clean = lines.map { it.copy(text = it.text.trim().replace("  ", " ")) }.filter { it.text.isNotEmpty() }
        fun Line.saysContain() = text.lowercase().contains("contain")

        // Strength: from a "contains" line first, else from any line, skipping prices.
        // The ingredients often wrap onto the next line or two.
        val strengthLines = mutableListOf<String>()
        clean.forEachIndexed { i, line ->
            if (!line.saysContain()) return@forEachIndexed
            strengthLines += line.text
            for (next in clean.drop(i + 1).take(2)) {
                if (isPriceOrBatch(next.text) || next.saysContain()) continue
                // Only a line that names an ingredient ("Vitamin D3 250 IU"), not a bare pack size ("60 ml").
                val words = removingStrengths(next.text).lowercase().split(" ").map { trimPunctuation(it) }
                    .filter { w -> w.length >= 3 && w !in formWords && w.any { it.isLetter() } }
                if (!continuesIngredients(next.text) && (strengths(next.text).isEmpty() || words.isEmpty())) break
                strengthLines += next.text
            }
        }
        var found = strengthLines.flatMap { strengths(it) }
        if (found.isEmpty()) {
            found = clean.sortedByDescending { it.height }.filter { !isPriceOrBatch(it.text) }.flatMap { strengths(it.text) }
        }
        val strength = found.distinct().take(3).joinToString(" + ").ifEmpty { null }

        // Name candidates: big lines made mostly of letters, not instructions or company text.
        // Lines that also carry a strength ("Paracetamol 650 mg") rank after plain big ones.
        val candidates = clean.filter { isNameLike(it.text) }
            .sortedWith(compareBy<Line> { strengths(it.text).isNotEmpty() }.thenByDescending { it.height })
            .map { tidyName(removingStrengths(it.text)) }.filter { it.length >= 3 }.toMutableList()
        clean.filter { it.saysContain() }.firstNotNullOfOrNull { genericName(it.text) }?.let { candidates += it }
        val names = candidates.distinctBy { it.lowercase() }

        val all = clean.joinToString("\n") { it.text }.lowercase()
        // A misread year far in the past isn't a believable expiry date.
        val expiry = expiry(clean.map { it.text })?.takeIf { it.takeLast(4).toInt() >= year - 1 }
        return Reading(names.firstOrNull(), names.drop(1).take(4), strength, unit(all), packCount(all), expiry, clean.size)
    }

    // MARK: Expiry

    private val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
    private val expiryWord = Regex(
        """\b(exp(?:iry)?(?:\.|\s)?(?:date|dt)?\.?|e\.?d\.?|use\s+before|best\s+before|use\s+by)\s*[:.\-]?\s*""",
        RegexOption.IGNORE_CASE)
    private val datePattern = Regex(
        """^((\d{1,2})[\s./\-](\d{1,2})[\s./\-](\d{2,4})|(\d{1,2})\s?[./\-]\s?(\d{4}|\d{2})|([a-z]{3})[a-z]*[\s./\-]*(\d{4}|\d{2}))(?!\d)""",
        RegexOption.IGNORE_CASE)

    /** The date that follows an expiry word, as "MM/YYYY". Null when there's none, or two that differ. */
    fun expiry(lines: List<String>): String? {
        val found = mutableSetOf<String>()
        lines.forEachIndexed { i, line ->
            for (m in expiryWord.findAll(line)) {
                var rest = line.substring(m.range.last + 1).trim()
                // The date can sit on the next line, under the label.
                if (rest.isEmpty() && i + 1 < lines.size) rest = lines[i + 1].trim()
                date(rest)?.let { found += it }
            }
        }
        return found.singleOrNull()
    }

    private fun date(text: String): String? {
        val m = datePattern.find(text) ?: return null
        fun g(i: Int) = m.groups[i]?.value
        val (month, rawYear) = when {
            g(3) != null -> g(3)!!.toInt() to g(4)!!.toInt()             // 12/04/2029 is day, month, year
            g(5) != null -> g(5)!!.toInt() to g(6)!!.toInt()             // 04/2029, 04.29
            else -> months.indexOf(g(7)!!.lowercase()) + 1 to g(8)!!.toInt()
        }
        val year = if (rawYear < 100) rawYear + 2000 else rawYear
        if (month !in 1..12 || year !in 2000..2099) return null
        return "${month.toString().padStart(2, '0')}/$year"
    }

    // MARK: Pieces

    private val strengthPattern = Regex(
        """(?<![\w.])(\d+(?:[.,]\d+)?)\s?(mg|mcg|µg|ug|g|ml|iu|%)(?:\s?/\s?(\d+(?:[.,]\d+)?)?\s?(ml|g|tab))?(?![a-z])""",
        RegexOption.IGNORE_CASE)

    private fun strengths(text: String): List<String> = strengthPattern.findAll(text).mapNotNull { m ->
        // "Each 5 ml contains": the 5 ml is the serving, not the strength.
        if (text.substring(m.range.last + 1).trim().lowercase().startsWith("contain")) return@mapNotNull null
        val number = m.groups[1]!!.value.replace(",", ".")
        val unit = when (val u = m.groups[2]!!.value.lowercase()) {
            "ug", "µg" -> "mcg"
            "iu" -> "IU"
            else -> u
        }
        var s = if (unit == "%") "$number%" else "$number $unit"
        m.groups[4]?.let { per -> s += "/" + (m.groups[3]?.let { it.value + " " } ?: "") + per.value.lowercase() }
        s
    }.toList()

    /** A wrapped line of an ingredients list: "eq. to Pantoprazole 40 mg". */
    private fun continuesIngredients(text: String): Boolean {
        val l = text.lowercase().trim()
        return listOf("eq", "to ", "equivalent", "and ", "+").any { l.startsWith(it) }
    }

    private fun removingStrengths(text: String): String = strengthPattern.replace(text, "").replace("  ", " ").trim()

    private fun isPriceOrBatch(text: String): Boolean {
        val l = text.lowercase()
        return listOf("mrp", "rs.", "rs ", "₹", "batch", "b.no", "mfg", "mfd", "exp", "lic", "price", "°", "store")
            .any { l.contains(it) }
    }

    private val skipWords = listOf("rx", "batch", "b.no", "mfg", "mfd", "exp", "mrp", "lic", "composition", "each",
        "contain", "store", "keep", "dosage", "directions", "direction", "warning", "schedule",
        "manufactured", "marketed", "distributed", "caution", "read", "only", "use",
        "ltd", "limited", "pvt", "inc.", "pharma", "laboratories", "labs", "healthcare",
        "www", ".com", "@", "price", "rs.", "₹", "reach", "children", "prescription",
        "physician", "doctor", "protect", "light", "moisture", "temperature",
        "film coated", "uncoated", "strip", "blister", "made in", "india", "customer")

    private val formWords = setOf("tablet", "tablets", "capsule", "capsules", "syrup", "suspension", "ip", "bp", "usp",
        "tabs", "gastro-resistant", "gastro", "resistant", "enteric", "coated", "prolonged",
        "release", "sustained", "extended", "modified", "oral", "solution", "drops", "sr", "er",
        "xr", "dispersible", "chewable", "soft", "gelatin", "and", "&")

    private fun trimPunctuation(word: String) = word.trim { !it.isLetterOrDigit() && !it.isWhitespace() }

    private fun isNameLike(text: String): Boolean {
        val l = text.lowercase()
        if (skipWords.any { l.contains(it) }) return false
        if (continuesIngredients(text) || l.startsWith("‘eq") || l.startsWith("'eq")) return false
        val words = l.split(" ").filter { it.isNotEmpty() }.map { trimPunctuation(it) }
        if (words.isNotEmpty() && words.all { it in formWords }) return false
        val letters = text.count { it.isLetter() }
        val total = text.count { !it.isWhitespace() }
        return letters >= 3 && letters.toDouble() / total >= 0.45 && text.length <= 32
    }

    private val trailing = setOf("tablet", "tablets", "tab", "tabs", "capsule", "capsules", "cap", "caps",
        "syrup", "suspension", "ip", "bp", "usp", "i.p.", "b.p.")

    /** Drops form words from the end and turns ALL CAPS into Title Case. */
    private fun tidyName(text: String): String {
        val words = text.split(" ").filter { it.isNotEmpty() }.toMutableList()
        while (words.size > 1 && words.last().lowercase() in trailing) words.removeAt(words.size - 1)
        return titled(words.joinToString(" "))
    }

    private fun titled(text: String): String {
        if (text.any { it.isLowerCase() }) return text
        var previous = ' '
        return text.map { c ->
            val out = if (previous.isLetterOrDigit() || previous == '\'') c.lowercaseChar() else c.uppercaseChar()
            previous = c
            out
        }.joinToString("")
    }

    /** "Each film coated tablet contains: Paracetamol IP 650 mg" → "Paracetamol". */
    private fun genericName(text: String): String? {
        val at = text.indexOf("contains", ignoreCase = true)
        if (at < 0) return null
        var rest = text.substring(at + "contains".length).trim(':', ' ', '.')
        strengthPattern.find(rest)?.let { rest = rest.substring(0, it.range.first) }
        val name = rest.split(" ").filter { it.isNotEmpty() && it.lowercase() !in setOf("ip", "bp", "usp", "i.p.", "b.p.") }
            .take(3).joinToString(" ").trim { !it.isLetterOrDigit() }
        return if (name.length >= 3 && isNameLike(name)) titled(name) else null
    }

    private fun unit(text: String): String? = when {
        Regex("""\bcapsules?\b|\bcaps\b|softgel""").containsMatchIn(text) -> "capsules"
        Regex("""\btablets?\b|\btabs?\b""").containsMatchIn(text) -> "tablets"
        Regex("""\bdrops\b""").containsMatchIn(text) -> "drops"
        Regex("""\bsachets?\b""").containsMatchIn(text) -> "sachets"
        Regex("""\bsyrup\b|\bsuspension\b|\boral solution\b""").containsMatchIn(text) -> "ml"
        else -> null
    }

    private val packPattern = Regex(
        """(?:(\d{1,3})\s?[x×]\s?)?(\d{1,3})\s?(tablets|tablet|tabs|capsules|capsule|caps|sachets)(?!\s*(?:ip|bp|usp)?\s*contain)""",
        RegexOption.IGNORE_CASE)

    // "10 x 15 tablets" is a box of strips: only the strip size (15) is sure.
    private fun packCount(text: String): Int? = packPattern.findAll(text)
        .map { it.groups[2]!!.value.toInt() }.filter { it in 2..500 }.toSet().singleOrNull()
}
