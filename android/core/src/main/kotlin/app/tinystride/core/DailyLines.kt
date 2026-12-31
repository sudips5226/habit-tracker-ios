package app.tinystride.core

// The daily lines for Today and the Daily line widget, one a day, in this order.
// After the last one it starts again from the first. The same 31 lines as the iPhone
// app's DailyLines.swift, approved by Sudip on Dec 30, 2026. A test checks they match.
object DailyLines {
    val lines: List<String> = listOf(
        "Start with the smallest one.",
        "Small is what lasts.",
        "One glass of water is a good decision.",
        "You don't need to feel ready to begin.",
        "A few steps now, a clearer head later.",
        "Keep the promise small and keep it.",
        "Look at what you did, not only what's left.",
        "Two minutes counts as a start.",
        "Yesterday is closed. Today is open.",
        "You deserve the care you give everyone else.",
        "Less than planned is more than nothing.",
        "Walk while the kettle boils.",
        "Show up first, and let the mood follow.",
        "Rest is part of the plan.",
        "You're further along than it feels.",
        "One tick changes how the day feels.",
        "Tiny steps, real distance.",
        "Coming back is part of the habit.",
        "Go outside for one song.",
        "Boring days build strong habits.",
        "Slow down for one breath.",
        "What you repeat gets easier.",
        "Half a walk is still a walk.",
        "Not every day has to be your best one.",
        "The next tick matters more than the last blank.",
        "Steady looks slow until you look back.",
        "Going to bed on time is a gift to tomorrow.",
        "Your pace is a fine pace.",
        "Notice one thing that went right.",
        "Some days you glide, some days you push. Both count.",
        "Small day or big day, you're still on your way.",
    )

    /**
     * The line for [day]: the first line on [start] (the first day the person saw one),
     * the next line each day after, starting over after the last.
     */
    fun line(day: String, start: String, list: List<String> = lines): String? {
        if (list.isEmpty() || DayKey.date(start) == null || DayKey.date(day) == null) return null
        val gap = DayKey.days(start, day)
        return if (gap < 0) list.first() else list[gap % list.size]
    }
}
