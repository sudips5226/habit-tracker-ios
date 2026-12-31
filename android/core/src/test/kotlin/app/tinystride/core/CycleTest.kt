package app.tinystride.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Kotlin side of CycleTests, CycleCorrectionTests and PredictionTests. */
class CycleTest {
    private fun data(vararg starts: String, length: Int = 5) = CycleData(enabled = true).also { c ->
        for (s in starts) for (i in 0 until length) c.set(CycleDay(DayKey.adding(i, s), if (i < 2) Flow.medium else Flow.light))
    }

    private fun chain(first: String, vararg gaps: Int) = gaps.fold(listOf(first)) { all, n -> all + DayKey.adding(n, all.last()) }
    private fun json(c: CycleData) = Codec.json.encodeToString(CycleData.serializer(), c)
    private val CycleData.flowDays get() = days.filter { it.flow != null }.map { it.day }

    @Test fun predictionsFromLoggedPeriods() {
        val c = data("2026-10-01", "2026-10-30", "2026-11-28")
        c.set(CycleDay(decKey(10), Flow.spotting))
        val s = CycleStats.of(c, decKey(17))
        assertEquals(listOf(29, 29), s.cycleLengths)
        assertEquals(listOf(29, 5, 10, 20), listOf(s.averageCycle, s.averagePeriod, s.daysUntilNext, s.cycleDay))
        assertEquals(decKey(27), s.nextStart)
        assertEquals("Period in 10 days", s.headline)
        assertEquals("Cycle day 20 of about 29", s.subline)
        assertEquals(DayKey.range(decKey(31), 5), s.predictedPeriod)
        assertEquals(DayKey.range(decKey(14), 7), s.fertileWindow)
        assertEquals("Period 5 days late", CycleStats.of(c, "2027-01-01").headline)
    }

    @Test fun oneDayGapIsOnePeriodAndOutliersIgnored() {
        val c = CycleData()
        for ((d, f) in listOf("2026-11-28" to Flow.heavy, "2026-11-29" to Flow.medium, decKey(1) to Flow.light, "2026-09-01" to Flow.medium)) {
            c.set(CycleDay(d, f))
        }
        val s = CycleStats.of(c, decKey(17))
        assertEquals(listOf(Period("2026-09-01", "2026-09-01"), Period("2026-11-28", decKey(1))), s.periods)
        assertTrue(s.cycleLengths.isEmpty() && !s.learned)
        assertEquals(decKey(26), s.nextStart)
        val none = CycleStats.of(CycleData(), decKey(17))
        assertEquals("Log your period to see predictions", none.headline)
        assertTrue(none.fertileWindow.isEmpty() && none.nextStart == null)
    }

    @Test fun startAndEndPeriod() {
        val c = CycleData()
        c.startPeriod(decKey(15), decKey(17))
        assertEquals(listOf(Flow.medium, Flow.medium, Flow.light), c.days.map { it.flow })
        assertEquals("Period day 3", CycleStats.of(c, decKey(17)).headline)
        assertEquals("Period day 4", CycleStats.of(c, decKey(18)).headline, "logged yesterday, still within a usual length")
        c.endPeriod(decKey(16))
        assertEquals(listOf(decKey(15), decKey(16)), c.days.map { it.day })
        c.set(CycleDay(decKey(20), Flow.light, setOf(CycleSymptom.cramps)))
        c.set(c.entry(decKey(20))!!.copy(flow = null))
        assertEquals(setOf(CycleSymptom.cramps), c.entry(decKey(20))?.symptoms)
        c.set(CycleDay(decKey(20)))
        assertNull(c.entry(decKey(20)))
    }

    @Test fun undoRestoresExactly() {
        val c = CycleData()
        c.startPeriod(decKey(1), decKey(10))
        c.set(CycleDay(decKey(11), Flow.heavy))
        c.set(CycleDay(decKey(18), symptoms = setOf(CycleSymptom.cramps), note = "tired"))
        val before = json(c)
        val start = c.startPeriod(decKey(18), decKey(18))
        assertEquals(listOf(decKey(18)), start.days)
        assertEquals("tired", c.entry(decKey(18))?.note)
        c.undo(start)
        assertEquals(before, json(c))
        val back = c.startPeriod(decKey(10), decKey(18))
        assertFalse(decKey(11) in back.days, "a day already logged isn't touched")
        c.undo(back)
        assertEquals(before, json(c))
    }

    @Test fun removePeriodKeepsOtherLogsAndOtherPeriods() {
        val c = CycleData()
        c.startPeriod(decKey(1), decKey(18))
        c.startPeriod(decKey(18), decKey(18))
        c.set(c.entry(decKey(18))!!.copy(symptoms = setOf(CycleSymptom.headache), temperature = 36.6))
        val before = json(c)
        val change = assertNotNull(c.removePeriod(decKey(18)))
        assertEquals((1..5).map { decKey(it) }, c.flowDays)
        assertEquals(36.6, c.entry(decKey(18))?.temperature)
        c.undo(change)
        assertEquals(before, json(c))
        assertNull(c.removePeriod(decKey(10)))
    }

    @Test fun removedHealthDaysStayHidden() {
        val c = CycleData()
        for (d in 1..3) c.set(CycleDay(decKey(d), Flow.medium, source = CycleSource.health), fromHealth = true)
        val change = c.removePeriod(decKey(2))!!
        assertEquals((1..3).map { decKey(it) }.toSet(), c.hiddenHealthDays)
        c.undo(change)
        assertTrue(c.hiddenHealthDays.isEmpty())
        c.set(c.entry(decKey(3))!!.copy(flow = null))
        assertTrue(decKey(3) in c.hiddenHealthDays)
        c.set(CycleDay(decKey(3), Flow.light))
        assertFalse(decKey(3) in c.hiddenHealthDays)
    }

    @Test fun irregularAndRegularCycles() {
        val odd = chain("2026-06-01", 26, 34, 27, 33, 26, 34)
        val s = CycleStats.of(data(*odd.toTypedArray()), DayKey.adding(5, odd.last()))
        assertTrue(s.isIrregular)
        assertEquals(4, s.variation)
        assertEquals(8, DayKey.days(s.nextEarliest!!, s.nextLatest!!))
        assertTrue(s.basisText!!.contains("vary by about 4 days"))
        val steady = chain("2026-01-05", 32, 32, 32, 28, 28, 28, 28)
        val r = CycleStats.of(data(*steady.toTypedArray()), DayKey.adding(3, steady.last()))
        assertEquals(29, r.averageCycle)
        assertEquals("Based on 7 cycles.", r.basisText)
        val gap = chain("2026-03-01", 28, 28, 58, 28, 28)
        assertEquals(listOf(28, 28, 28, 28), CycleStats.of(data(*gap.toTypedArray()), DayKey.adding(2, gap.last())).cycleLengths)
    }

    @Test fun ovulationSigns() {
        val starts = listOf("2026-09-01", "2026-10-01", "2026-10-31", "2026-11-30")
        val c = data(*starts.toTypedArray())
        for (next in starts.drop(1)) c.set(CycleDay(DayKey.adding(-13, next), lhTest = LHTest.positive))
        c.healthPositiveLH = listOf(decKey(14))
        val s = CycleStats.of(c, decKey(17))
        assertEquals(12, s.lutealLength)
        assertEquals(decKey(15) to OvulationBasis.lhTest, s.ovulationDay to s.ovulationBasis)
        assertEquals(decKey(27) to decKey(26), s.nextStart to s.nextEarliest)
        assertEquals(4, s.foundOvulations.size)

        val t = data("2026-10-20", "2026-11-17")
        t.healthTemperatures = (0 until 20).associate {
            val d = DayKey.adding(it, "2026-11-20")
            d to if (d < decKey(2)) 36.25 + (it % 3) * 0.05 else 36.6
        }
        val rise = CycleStats.of(t, decKey(9))
        assertEquals(Triple(decKey(1), OvulationBasis.temperature, decKey(15)), Triple(rise.ovulationDay, rise.ovulationBasis, rise.nextStart))
        t.healthTemperatures = emptyMap()
        assertEquals(OvulationBasis.estimate, CycleStats.of(t, decKey(9)).ovulationBasis)
    }

    @Test fun periodSoonNotification() {
        val state = ReminderPlanner.TodayState(periodSoon = ReminderPlanner.PeriodSoon(decKey(18), 2))
        val plan = ReminderPlanner(india, 3).plan(emptyList(), state, dec(17, 20)).single()
        assertEquals("Cycle", plan.title)
        assertEquals("Your period may start in about 2 days.", plan.body)
        assertEquals(9, plan.date.hour)
    }
}
