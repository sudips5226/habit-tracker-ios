package app.tinystride.core

import java.io.File
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Opens files made by the iPhone app's own code (android/interop) and checks that this code
 * works out the same answers from them. It also writes the same files itself, into
 * build/interop, for the Swift side to check the other way round.
 */
class SameAsIPhoneTest {
    private class Case(val name: String, val today: String, val hour: Int)
    private val cases = listOf(Case("demo", "2026-12-30", 18), Case("busy", "2026-12-31", 12), Case("fresh", "2027-01-05", 9))

    private fun golden(name: String): ByteArray = javaClass.getResourceAsStream("/golden/$name")!!.readBytes()
    private val out = File("build/interop").apply { mkdirs() }

    @Test fun backupsReadTheSame() {
        for (c in cases) {
            val text = golden("${c.name}-backup.json").decodeToString()
            val data = Backup.read(text)
            assertEquals(golden("${c.name}-answers.txt").decodeToString(), answers(data, c).joinToString("\n") + "\n", c.name)
            assertEquals(golden("${c.name}-export.csv").decodeToString(), CSVExport.make(data), c.name)

            // Written out and read back, nothing is lost.
            val again = Backup.make(data)
            assertEquals(Codec.encode(data), Codec.encode(Backup.read(again)))
            File(out, "${c.name}-backup.json").writeText(again)
            File(out, "${c.name}-answers.txt").writeText(answers(data, c).joinToString("\n") + "\n")
            if (data.medicines.medicines.isNotEmpty()) {
                File(out, "${c.name}-medicines.tinystride").writeText(MedicineShare.make(data.medicines.medicines))
            }
        }
    }

    @Test fun sharedMedicinesOpen() {
        val read = MedicineShare.read(golden("busy-medicines.tinystride"), "2026-12-31")
        val own = Backup.read(golden("busy-backup.json").decodeToString()).medicines.medicines
        assertEquals(own.map { listOf(it.name, it.times, it.weekdays, it.perDose, it.unit, it.courseDays, it.followUpMinutes, it.expiry) },
            read.map { listOf(it.name, it.times, it.weekdays, it.perDose, it.unit, it.courseDays, it.followUpMinutes, it.expiry) })
        assertEquals(listOf("2026-12-27", "2026-12-31", "2026-12-31"), read.map { it.startDay })
        assertEquals(1, MedicineShare.read(golden("demo-medicines.tinystride"), "2026-12-30").size)
    }

    @Test fun packsReadTheSame() {
        fun l(text: String, height: Double) = PackReader.Line(text, height)
        val packs = listOf(
            listOf(l("Rx", 0.03), l("DOLO-650", 0.12), l("Paracetamol Tablets IP", 0.05), l("Each uncoated tablet contains:", 0.02),
                l("Paracetamol IP 650 mg", 0.02), l("15 Tablets", 0.03), l("Micro Labs Limited", 0.02), l("B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029", 0.02)),
            listOf(l("Pan 40", 0.1), l("Each gastro-resistant tablet contains: Pantoprazole Sodium IP", 0.03), l("eq. to Pantoprazole 40mg", 0.03),
                l("EXP.DT. OCT.2027", 0.02), l("MRP Rs 155.00", 0.02)),
            listOf(l("SHELCAL 500", 0.1), l("Calcium & Vitamin D3 Tablets", 0.06), l("Each film coated tablet contains: Calcium Carbonate 1250 mg", 0.03),
                l("Vitamin D3 250 IU", 0.03), l("10 x 15 tablets", 0.03), l("Use before", 0.02), l("03/28", 0.02)),
            listOf(l("Calpol", 0.1), l("Paracetamol Oral Suspension IP", 0.04), l("Each 5 ml contains: Paracetamol IP 250 mg", 0.02), l("60 ml", 0.03)),
            listOf(l("OTRIVIN ADULT", 0.09), l("Xylometazoline 0.1% w/v", 0.04), l("Nasal drops", 0.04), l("10 ml", 0.02)),
        )
        val mine = packs.map { PackReader.read(it, 2026) }.joinToString("") {
            "${it.name ?: "-"} | ${it.otherNames.joinToString("; ")} | ${it.strength ?: "-"} | ${it.unit ?: "-"} | ${it.packCount ?: "-"} | ${it.expiry ?: "-"} | ${it.linesRead}\n"
        }
        assertEquals(golden("packs-answers.txt").decodeToString(), mine)
    }

    /** The sample data is made up the same way in both apps. */
    @Test fun demoDataIsTheSame() {
        val c = cases[0]
        val mine = answers(Backup.read(Backup.make(Demo.data(c.today, india))), c)
        val theirs = golden("demo-answers.txt").decodeToString().trimEnd('\n').split("\n")
        val id = Regex("[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}")
        assertEquals(theirs.map { it.replace(id, "id") }, mine.map { it.replace(id, "id") })
        assertTrue(mine.size > 60)
    }

    // The same lines, in the same order, as answers() in android/interop/Sources/interop/main.swift.
    private fun answers(data: AppData, c: Case): List<String> {
        val today = c.today
        val now = DayKey.at(today, TimeOfDay(c.hour, 10), india)!!
        val index = DayIndex(data)
        val week = data.settings.weekStartsOn
        val out = mutableListOf<String>()
        fun n(d: Double) = "%.4f".format(Locale.ROOT, d)

        for (h in data.habits.sortedBy { it.order }) {
            val s = index.status(h, today)
            out += "habit ${h.name} | ${h.kind.name} | ${h.schedule.describe(week)} | ${n(s.value)}/${n(s.goal)} ${s.done}"
            out += "  ${data.detail(h, s, index, today, today)} | rest ${index.scheduleDay(h, today, today, week).isRest} | streak ${index.streak(h, today, week, india)}"
            out += "  " + DayKey.range(today, 30).joinToString("") {
                when (index.activity(h, it, today, week, india)) {
                    Activity.done -> "x"; Activity.open -> "o"; Activity.rest -> "-"; Activity.beforeStart -> "."
                }
            }
        }
        val g = Glance.of(data, today, now, india)
        out += "glance ${g.water?.text ?: "-"} | ${g.steps?.text ?: "-"} | ${g.habitsText} | ${g.nextDose?.let { "${it.name} ${it.time} ${it.overdue}" } ?: "-"}"
        for (d in DayKey.range(today, 12)) out += "note $d ${ProgressNote.note(data, d, india) ?: "-"}"
        for (i in Insights.all(data, index, today, india)) {
            out += "insight ${i.kind.name} ${i.ready} ${i.suggestedGoalText ?: "-"}"
            out += i.lines.map { "  $it" }
        }
        val r = WeekReview.of(data, today)
        out += "review ${r.headline} | ${r.perfectDays}"
        for (row in r.rows) out += "  ${row.name} | ${row.summary} | ${row.change} | ${row.doneText} | ${n(row.score)}"
        for (month in listOf(today.take(7), DayKey.adding(-31, today).take(7))) {
            val m = MonthReport.of(data, month, today, now, india)
            out += "month ${m.title} | ${m.headline}"
            for (row in m.rows) out += "  ${row.name} | ${row.doneText} | ${row.bestRun} | ${row.average ?: "-"} | ${row.cells.joinToString("") { it.name.take(1) }}"
            for (med in m.medicines) out += "  ${med.name}: ${med.text}"
        }
        val doc = DoctorReport.of(data, DoctorReport.Options(DayKey.adding(-9, today), today, habits = true, cycle = true, name = "Test"), today, now, india)
        out += "doctor ${doc.title} | ${doc.subtitle}"
        for (t in doc.tables) {
            out += "  ${t.title} | ${t.note ?: "-"} | ${t.columns.joinToString(",")}"
            out += t.rows.map { "    " + it.joinToString(" | ") }
        }
        val meds = data.medicines
        for (m in meds.medicines) out += "medicine ${m.name} | ${m.publicName} | ${m.courseText(today) ?: "-"} | ${m.lastDay ?: "-"} | ${meds.stockText(m) ?: "-"} | low ${meds.isRunningLow(m, today)} | finished ${m.isFinished(today)}"
        for (p in meds.plannedNotifications(now, 2, india)) out += "dose ${iso(p.date)} | ${p.title} | ${p.body} | ${p.id}"
        val s = CycleStats.of(data.cycle, today)
        out += "cycle ${s.headline} | ${s.subline ?: "-"} | ${s.nextStart ?: "-"} ${s.nextEarliest ?: "-"} ${s.nextLatest ?: "-"} | ${s.ovulationDay ?: "-"} ${s.ovulationBasis.name} | ${s.averageCycle} ${s.averagePeriod} ${s.lutealLength} | ${s.basisText ?: "-"}"
        out += "  periods " + s.periods.joinToString(" ") { "${it.start}..${it.end}" }
        return out
    }

    private fun iso(d: Instant) = DateTimeFormatter.ISO_INSTANT.format(d)
}
