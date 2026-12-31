package app.tinystride.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * A month at a glance, from what was logged. Rest days are left out of the counts, days
 * before a habit existed don't count, and nothing is called missed.
 */
data class MonthReport(
    /** "2026-12". */
    val month: String,
    val title: String,
    val days: List<String>,
    val rows: List<Row>,
    val medicines: List<MedicineRow>,
    val headline: String,
) {
    enum class Cell { done, open, rest, none, future }

    data class Row(
        val id: String, val name: String, val icon: String, val color: String,
        /** One per day of the month. */
        val cells: List<Cell>,
        val done: Int, val planned: Int, val bestRun: Int,
        /** "Average 6,420 steps a day" for habits with amounts, null for ticks. */
        val average: String?,
    ) {
        val doneText: String get() = "$done of $planned planned days"
    }

    data class MedicineRow(val id: String, val name: String, val taken: Int, val skipped: Int, val notMarked: Int) {
        val text: String
            get() = listOfNotNull("$taken taken", if (skipped > 0) "$skipped skipped" else null,
                if (notMarked > 0) "$notMarked not marked" else null).joinToString(", ")
    }

    companion object {
        fun of(data: AppData, month: String, today: String, now: Instant = Instant.now(),
               zone: ZoneId = ZoneId.systemDefault()): MonthReport {
            val first = DayKey.date("$month-01") ?: LocalDate.now(zone).withDayOfMonth(1)
            val days = (0 until first.lengthOfMonth()).map { DayKey.key(first.plusDays(it.toLong())) }
            val title = first.format(DateTimeFormatter.ofPattern("LLLL yyyy", Locale.ENGLISH))
            val index = DayIndex(data)
            val week = data.settings.weekStartsOn
            val rows = data.activeHabits.map { habit ->
                val created = index.startDay(habit, zone)
                var run = 0
                var best = 0
                var total = 0.0
                var counted = 0
                val cells = days.map { day ->
                    val status = index.status(habit, day)
                    val cell = when {
                        day > today -> Cell.future
                        status.done -> Cell.done
                        day < created -> Cell.none
                        index.scheduleDay(habit, day, today, week).isRest -> Cell.rest
                        day == today -> Cell.future       // today isn't over yet
                        else -> Cell.open
                    }
                    if (cell == Cell.done) {
                        run += 1
                        best = maxOf(best, run)
                    } else if (cell == Cell.open) {
                        run = 0
                    }
                    if (day in created..today) {
                        total += status.value
                        counted += 1
                    }
                    cell
                }
                val done = cells.count { it == Cell.done }
                val measured = habit.input != InputType.tick || habit.kind == HabitKind.steps || habit.kind == HabitKind.sleep
                val average = if (measured && counted > 0 && total > 0) averageText(data, habit, total / counted) else null
                Row(habit.id, habit.name, habit.icon, habit.color, cells, done, done + cells.count { it == Cell.open }, best, average)
            }
            val meds = data.medicines.active.mapNotNull { m ->
                val only = MedicineData(listOf(m), data.medicines.doses)
                val states = days.filter { it <= today }.flatMap { only.doses(it, now, zone) }.map { it.state }
                val row = MedicineRow(m.id, m.name, states.count { it is DoseState.Taken },
                    states.count { it is DoseState.Skipped }, states.count { it is DoseState.NotMarked })
                if (row.taken + row.skipped + row.notMarked > 0) row else null
            }
            val done = rows.sumOf { it.done }
            val planned = rows.sumOf { it.planned }
            val headline = if (planned == 0) "Nothing logged in $title yet."
                           else "$done of $planned planned habit days done in $title."
            return MonthReport(month, title, days, rows, meds, headline)
        }

        private fun averageText(data: AppData, habit: Habit, avg: Double): String? = when (habit.kind) {
            HabitKind.steps -> "Average ${Format.whole(avg)} steps a day"
            HabitKind.sleep -> "Average ${Format.oneDecimal(avg)} h a night"
            HabitKind.water -> if (data.settings.waterUnit == WaterUnit.glasses) "Average ${data.waterAmount(avg)} glasses a day"
                               else "Average ${Format.whole(avg)} ml a day"
            else -> if (habit.unit.isEmpty()) null else "Average ${Format.oneDecimal(avg)} ${habit.unit} a day"
        }
    }
}

/**
 * What goes into the summary for a doctor. Only the sections the person ticks, for the dates
 * they pick. It lists what was logged, writes "not logged" for days with nothing, says "not
 * marked" for doses with no mark, labels any predicted date as an estimate, and draws no
 * conclusions.
 */
data class DoctorReport(val title: String, val subtitle: String, val tables: List<Table>, val footer: String) {
    data class Options(
        val from: String, val through: String,
        val medicines: Boolean = true, val water: Boolean = true, val habits: Boolean = false,
        /** Off until the person ticks it. */
        val cycle: Boolean = false,
        val name: String = "",
    ) {
        val hasAny: Boolean get() = medicines || water || habits || cycle
    }

    data class Table(val title: String, val note: String?, val columns: List<String>, val rows: List<List<String>>)

    companion object {
        fun of(data: AppData, o: Options, today: String, now: Instant = Instant.now(),
               zone: ZoneId = ZoneId.systemDefault()): DoctorReport {
            val through = minOf(o.through, today)
            val days = DayKey.range(through, maxOf(DayKey.days(o.from, through) + 1, 0))
            val index = DayIndex(data)
            val tables = mutableListOf<Table>()

            if (o.medicines) {
                val rows = days.flatMap { data.medicines.doses(it, now, zone) }.map { dose ->
                    val state = when (val s = dose.state) {
                        is DoseState.Taken -> {
                            val t = s.at.atZone(zone)
                            "Taken ${clock(TimeOfDay(t.hour, t.minute))}"
                        }
                        DoseState.Skipped -> "Skipped"
                        DoseState.NotMarked -> "Not marked"
                        DoseState.Upcoming, DoseState.Overdue -> "Not marked yet"
                    }
                    listOf(pretty(dose.day), clock(dose.slot), dose.medicine.name, state)
                }
                tables += Table("Medicines", if (rows.isEmpty()) "No medicines planned in these dates."
                    else "As marked in the app. \"Not marked\" means nothing was recorded, not that a dose was missed.",
                    listOf("Date", "Planned", "Medicine", "Recorded"), rows)
            }

            val water = data.habit(HabitKind.water)
            if (o.water && water != null) {
                val rows = days.map { day ->
                    val ml = index.status(water, day).value
                    listOf(pretty(day), when {
                        ml <= 0 -> "Not logged"
                        data.settings.waterUnit == WaterUnit.glasses -> "${data.waterAmount(ml)} glasses (${Format.whole(ml)} ml)"
                        else -> "${Format.whole(ml)} ml"
                    })
                }
                tables += Table("Water", "Totals as logged.", listOf("Date", "Water"), rows)
            }

            if (o.habits) {
                val rows = data.activeHabits.filter { it.kind != HabitKind.water }.map { habit ->
                    listOf(habit.name, "${days.count { index.status(habit, it).done }} of ${days.size} days")
                }
                tables += Table("Habits", "Days marked done in the app.", listOf("Habit", "Done"), rows)
            }

            if (o.cycle && data.cycle.enabled) {
                val rows = days.mapNotNull { data.cycle.entry(it) }.filter { !it.isEmpty }.map { e ->
                    val parts = listOfNotNull(e.flow?.label,
                        e.symptoms.map { it.label }.sorted().joinToString(", ").ifEmpty { null },
                        e.lhTest?.let { "LH test ${it.label.lowercase()}" },
                        e.temperature?.let { "${Format.compact((it * 100).rounded() / 100)} °C" })
                    listOf(pretty(e.day), parts.joinToString("; "))
                }
                var note = "Days with nothing logged are left out."
                CycleStats.of(data.cycle, today).nextStart?.let {
                    note += " Next period, estimated from past cycles (an estimate, not a medical prediction): around ${pretty(it)}."
                }
                tables += Table("Cycle", note, listOf("Date", "Logged"), rows)
            }

            return DoctorReport(
                title = if (o.name.isBlank()) "Health log" else "Health log: ${o.name}",
                subtitle = "${pretty(o.from)} to ${pretty(through)} · made with Tinystride on ${pretty(today)}",
                tables = tables,
                footer = "Recorded by the user in Tinystride. Not a medical record and not checked by Tinystride.")
        }

        private val format = DateTimeFormatter.ofPattern("EEE d MMM yyyy", Locale.ENGLISH)
        fun pretty(day: String): String = DayKey.date(day)?.format(format) ?: day
    }
}
