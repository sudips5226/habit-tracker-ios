package app.tinystride.core

import kotlin.test.Test
import kotlin.test.assertEquals

class StepTallyTest {
    private val on = dec(1)
    private fun StepTally.read(count: Long, day: Int, hour: Int, minute: Int = 0, switchedOn: java.time.Instant = on) =
        reading(count, dec(day, hour, minute), switchedOn, india)

    @Test fun addsWhatWasWalkedSinceTheLastReading() {
        val t = StepTally().read(40_000, 17, 9).read(41_200, 17, 10).read(41_200, 17, 11).read(43_000, 17, 20)
        assertEquals(mapOf(decKey(17) to 3000.0), t.days, "the first reading only sets the starting point")
    }

    @Test fun startsAgainAfterTheRestart() {
        val t = StepTally().read(40_000, 17, 9).read(41_000, 17, 10).read(500, 17, 12, switchedOn = dec(17, 11))
        assertEquals(1500.0, t.days[decKey(17)])
        // Restarted and already past the old count.
        val more = StepTally().read(100, 17, 9).read(900, 17, 12, switchedOn = dec(17, 11))
        assertEquals(900.0, more.days[decKey(17)])
    }

    @Test fun sharesStepsOverMidnightAndOldDaysGo() {
        val t = StepTally().read(1000, 17, 23).read(1400, 18, 1)
        assertEquals(200.0 to 200.0, t.days[decKey(17)] to t.days[decKey(18)])
        val long = t.read(1500, 18, 2).reading(9000, at(2027, 2, 10, 9), on, india)
        assertEquals(StepTally.keepDays + 1, long.days.size)
        assertEquals(9000L, long.lastCount)
    }

    @Test fun higherOfTwoSources() {
        assertEquals(mapOf("a" to 5.0, "b" to 2.0), higherOf(mapOf("a" to 5.0), mapOf("a" to 3.0, "b" to 2.0)))
    }
}
