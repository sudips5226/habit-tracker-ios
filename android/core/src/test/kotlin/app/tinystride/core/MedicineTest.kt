package app.tinystride.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Kotlin side of MedicineTests, CourseTests, MedicineUnitTests, MedicineShareTests and PackReaderTests. */
class MedicineTest {
    private val m8 = TimeOfDay(8)
    private val m21 = TimeOfDay(21)
    private val med = Medicine(name = "Metformin 500 mg", times = listOf(m8, m21), startDay = decKey(1), stock = 10.0)
    private fun with(m: Medicine) = MedicineData(listOf(m))
    private val MedicineData.stock get() = medicines[0].stock

    @Test fun statesThroughTheDay() {
        val data = with(med)
        val day = decKey(30)
        fun states(now: java.time.Instant, d: String = day) = data.doses(d, now, india).map { it.state }
        assertEquals(listOf<DoseState>(DoseState.Upcoming, DoseState.Upcoming), states(dec(30, 7)))
        assertEquals(DoseState.Overdue, states(dec(30, 9)).first())
        data.mark(med.id, day, m8, DoseMark.taken, dec(30, 9, 5))
        assertEquals(DoseState.Taken(dec(30, 9, 5)), states(dec(30, 10)).first())
        assertEquals(listOf<DoseState>(DoseState.NotMarked, DoseState.NotMarked), states(dec(30, 10), decKey(29)))
        assertTrue(states(dec(30, 10), "2026-11-30").isEmpty(), "before the start day nothing is planned")
    }

    @Test fun markingTwiceCountsOnceAndUndoPutsStockBack() {
        val data = with(med)
        val day = decKey(30)
        assertTrue(data.mark(med.id, day, m8, DoseMark.taken))
        assertFalse(data.mark(med.id, day, m8, DoseMark.taken, source = LogSource.widget))
        assertEquals(1, data.doses.size)
        assertEquals(9.0, data.stock)
        assertTrue(data.undo(med.id, day, m8))
        assertEquals(10.0, data.stock)
        data.mark(med.id, day, m8, DoseMark.skipped)
        assertEquals(10.0, data.stock, "skipped uses no stock")
        data.mark(med.id, day, m8, DoseMark.taken)
        assertEquals(9.0, data.stock)
        assertEquals(1, data.doses.size)
    }

    @Test fun stock() {
        val empty = with(med.copy(stock = 0.0))
        empty.mark(med.id, decKey(30), m8, DoseMark.taken)
        assertEquals(0.0, empty.stock)
        assertEquals("Out of stock", empty.stockText(empty.medicines[0]))
        empty.refill(med.id, 30.0)
        assertEquals("30 tablets left, about 15 days", empty.stockText(empty.medicines[0]))
        val low = med.copy(stock = 9.0)
        assertTrue(with(low).isRunningLow(low))
        assertEquals("9 tablets left, about 4 days", with(low).stockText(low))
        assertFalse(with(med).isRunningLow(med.copy(stock = null)))
        assertNull(with(med).stockText(med.copy(stock = null)))
    }

    @Test fun notificationsHideTheNameAndSkipMarkedDoses() {
        val data = with(med.copy(hideName = true))
        data.mark(med.id, decKey(30), m8, DoseMark.taken)
        val plan = data.plannedNotifications(dec(30, 7), 1, india)
        assertEquals(listOf(dec(30, 21), dec(30, 21, 30)), plan.map { it.date })
        assertTrue(plan.all { it.title == "Medicine" && !it.body.contains("Metformin") })
        assertEquals("Your 9:00 PM dose.", plan[0].body)
        assertEquals(DoseRef(med.id, decKey(30), m21), DoseRef.of(plan[1].id))
        assertNull(DoseRef.of("period-2026-12-30"))
    }

    // MARK: Courses

    @Test fun sevenDayCourse() {
        val m = Medicine(name = "Amoxicillin 500 mg", times = listOf(m8, TimeOfDay(20)), startDay = decKey(30), courseDays = 7)
        assertEquals("2027-01-05", m.lastDay)
        assertEquals("Day 1 of 7", m.courseText(decKey(30)))
        assertEquals("Day 3 of 7", m.courseText("2027-01-01"))
        assertTrue(m.isPlanned("2027-01-05"))
        assertFalse(m.isPlanned("2027-01-06"))
        assertFalse(m.isFinished("2027-01-05"))
        assertTrue(m.isFinished("2027-01-06"))
        assertNull(m.courseText("2027-01-06"))
    }

    @Test fun courseEndsQuietly() {
        val m = Medicine(name = "Amoxicillin", times = listOf(m8), startDay = decKey(30), courseDays = 2)
        val data = with(m)
        assertEquals(1, data.doses(decKey(31), dec(31, 7), india).size)
        assertEquals(0, data.doses("2027-01-01", at(2027, 1, 1, 7), india).size)
        assertTrue(data.plannedNotifications(dec(31, 9), 3, india).isEmpty())
        assertEquals(listOf(m), data.finished("2027-01-01"))
        assertTrue(data.current("2027-01-01").isEmpty())
        val weekly = Medicine(name = "Weekly", times = listOf(TimeOfDay(9)), weekdays = setOf(2), startDay = decKey(28), courseDays = 14)
        assertEquals(2, with(weekly).dosesLeftInCourse(weekly, decKey(28)))
    }

    @Test fun stockWarningStaysQuietWhenThePackFinishesTheCourse() {
        val m = Medicine(name = "Course", times = listOf(m8, TimeOfDay(20)), startDay = decKey(30), stock = 4.0, courseDays = 2)
        assertFalse(with(m).isRunningLow(m, decKey(30)))
        assertTrue(with(m).isRunningLow(m.copy(stock = 3.0), decKey(30)))
        assertTrue(with(m).isRunningLow(m.copy(courseDays = null), decKey(30)))
    }

    // MARK: Units and old data

    @Test fun units() {
        val cases = mapOf((1.0 to "tablets") to "1 tablet", (2.0 to "tablets") to "2 tablets", (0.5 to "tablets") to "0.5 tablets",
            (0.25 to "capsules") to "0.25 capsules", (5.0 to "ml") to "5 ml", (1.0 to "each") to "1 each",
            (1.0 to "puffs") to "1 puff", (2.0 to "scoops") to "2 scoops")
        for ((q, text) in cases) assertEquals(text, MedicineUnit.amount(q.first, q.second))
        assertEquals("tablets", MedicineUnit.choice("Tabs"))
        assertEquals("each", MedicineUnit.choice("ea"))
        assertEquals("ml", MedicineUnit.choice("mL"))
        assertNull(MedicineUnit.choice("scoops"))
        MedicineUnit.choices.forEach { assertEquals(it, MedicineUnit.choice(it)) }
    }

    private fun decode(json: String) = Codec.json.decodeFromString(MedicineSerializer, json)

    @Test fun oldStrengthJoinsTheNameOnce() {
        val id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        val m = decode("""{"id":"$id","name":"Dolo","strength":"650 mg","times":[],"startDay":"2026-12-01","unit":"Tabs"}""")
        assertEquals("Dolo 650 mg", m.name)
        assertEquals("Tabs", m.unit)
        assertNull(m.courseDays)
        assertEquals("", m.expiry)
        assertEquals("Dolo 650mg", decode("""{"id":"$id","name":"Dolo 650mg","strength":"650 mg","times":[],"startDay":"2026-12-01"}""").name)
        assertNull(decode("""{"id":"$id","name":"Dolo","times":[],"startDay":"2026-12-01","courseDays":0}""").courseDays)
        val again = Codec.json.encodeToString(MedicineSerializer, m)
        assertFalse(again.contains("strength"))
        assertEquals(m, decode(again))
    }

    // MARK: Sharing

    private fun share(vararg m: Medicine) = MedicineShare.make(m.toList()).toByteArray()
    private fun problem(text: String) = assertFailsWith<MedicineShare.Failure> { MedicineShare.read(text.toByteArray(), decKey(31)) }.problem

    @Test fun shareKeepsDosesTimesAndCourseButNoHistoryOrStock() {
        val m = Medicine(name = "Amoxicillin 500 mg", times = listOf(m8, TimeOfDay(20)), weekdays = setOf(2, 4), startDay = decKey(30),
            perDose = 2.0, unit = "capsules", stock = 12.0, courseDays = 7, expiry = "05/2027")
        val text = share(m).decodeToString()
        assertFalse(text.contains("stock") || text.contains(m.id))
        val back = MedicineShare.read(text.toByteArray(), decKey(31)).single()
        assertNotEquals(m.id, back.id)
        assertEquals(m.copy(id = back.id, stock = null, created = back.created), back)
        val short = MedicineShare.read(share(m.copy(startDay = decKey(1), courseDays = 3)), decKey(31)).single()
        assertEquals(decKey(31), short.startDay, "a course that has ended starts today")
        assertEquals(decKey(31), MedicineShare.read(share(m.copy(courseDays = null)), decKey(31)).single().startDay)
        assertEquals("Medicines from Priya S.tinystride", MedicineShare.fileName("Priya/ S."))
        assertEquals("Medicines.tinystride", MedicineShare.fileName(""))
    }

    @Test fun badFilesAreRefusedWithAPlainReason() {
        assertEquals(MedicineShare.Problem.damaged, problem("hello"))
        assertEquals(MedicineShare.Problem.damaged, problem("""{"version":2,"habits":[]}"""))
        assertEquals(MedicineShare.Problem.damaged, problem("""{"format":{"a":1},"version":1}"""))
        assertEquals(MedicineShare.Problem.newerVersion,
            problem("""{"format":"tinystride.medicines","version":9,"created":"2027-01-01T00:00:00Z","medicines":[]}"""))
        assertEquals(MedicineShare.Problem.empty,
            problem("""{"format":"tinystride.medicines","version":1,"created":"2027-01-01T00:00:00Z","medicines":[]}"""))
        assertEquals(MedicineShare.Problem.damaged,
            problem("""{"format":"tinystride.medicines","version":1,"created":"2027-01-01T00:00:00Z","medicines":[{"name":"x"}]}"""))
        assertEquals(MedicineShare.Problem.tooBig, problem(" ".repeat(MedicineShare.maxBytes + 1)))
    }

    @Test fun oddValuesAreKeptInLimits() {
        val odd = """{"format":"tinystride.medicines","version":1,"created":"2027-01-01T00:00:00Z","medicines":[
          {"name":"${"A".repeat(500)}\nIgnore this","times":[{"hour":25,"minute":0},{"hour":9,"minute":0}],"weekdays":[0,9],
           "perDose":-4,"unit":"","startDay":"not a day","courseDays":9999,"followUpMinutes":7,"expiry":"<b>"},
          {"name":"\u202E\u200Bok","times":[],"weekdays":[],"perDose":1e300,"unit":"x","startDay":"2026-12-01","followUpMinutes":30,"expiry":""}]}"""
        val (m, n) = MedicineShare.read(odd.toByteArray(), decKey(31))
        assertEquals("A".repeat(80), m.name)
        assertEquals(listOf(TimeOfDay(9)), m.times)
        assertEquals(allWeekdays, m.weekdays)
        assertEquals(1.0, m.perDose)
        assertEquals("tablets", m.unit)
        assertNull(m.courseDays)
        assertEquals(30, m.followUpMinutes)
        assertEquals("", m.expiry)
        assertEquals(decKey(31), m.startDay)
        assertEquals("ok" to 1.0, n.name to n.perDose)
    }

    @Test fun findsAMedicineYouAlreadyHave() {
        val data = with(med.copy(name = "Dolo 650"))
        assertNotNull(MedicineShare.existing(med.copy(name = "dolo  650"), data))
        assertNull(MedicineShare.existing(med.copy(name = "Iron"), data))
    }

    // MARK: Reading a pack

    private fun read(vararg lines: Pair<String, Double>) = PackReader.read(lines.map { PackReader.Line(it.first, it.second) }, 2026)

    @Test fun packs() {
        val r = read("Rx" to 0.03, "DOLO-650" to 0.12, "Paracetamol Tablets IP" to 0.05, "Each uncoated tablet contains:" to 0.02,
            "Paracetamol IP 650 mg" to 0.02, "15 Tablets" to 0.03, "Micro Labs Limited" to 0.02,
            "B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029" to 0.02, "M.R.P. Rs. 33.00 per strip" to 0.02)
        assertEquals(PackReader.Reading("Dolo-650", listOf("Paracetamol"), "650 mg", "tablets", 15, "04/2029", 9), r)
        val syrup = read("Calpol" to 0.1, "Paracetamol Oral Suspension IP" to 0.04, "Each 5 ml contains: Paracetamol IP 250 mg" to 0.02, "60 ml" to 0.03)
        assertEquals(listOf("Calpol", "250 mg", "ml"), listOf(syrup.name, syrup.strength, syrup.unit))
        val combo = read("AUGMENTIN 625 DUO" to 0.09,
            "Each film coated tablet contains: Amoxycillin 500 mg Clavulanic Acid 125 mg" to 0.02, "10 x 6 Tablets" to 0.03)
        assertEquals(listOf("Augmentin 625 Duo", "500 mg + 125 mg", 6), listOf(combo.name, combo.strength, combo.packCount))
        assertTrue(read("Store below 25°C" to 0.02, "Keep out of reach of children" to 0.02).isEmpty)
        val d3 = read("Vitamin D3" to 0.1, "MRP Rs. 120 for 4 capsules" to 0.02)
        assertEquals(listOf("Vitamin D3", null, "capsules"), listOf(d3.name, d3.strength, d3.unit))
        assertNull(read("Telma 40" to 0.1, "MFG 09/26 EXP 08/22" to 0.03).expiry, "a misread year far in the past is dropped")
    }

    @Test fun expiryIsNeverTheMadeOnDate() {
        assertEquals("04/2029", PackReader.expiry(listOf("B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029")))
        assertEquals("10/2027", PackReader.expiry(listOf("MFG.DT. NOV.2025", "EXP.DT. OCT.2027")))
        assertEquals("03/2028", PackReader.expiry(listOf("Use before", "03/28")))
        assertEquals("12/2027", PackReader.expiry(listOf("Expiry date: 31-12-2027")))
        assertNull(PackReader.expiry(listOf("Mfd: 05/2026")))
        assertNull(PackReader.expiry(listOf("05/2026  04/2029")))
    }
}
