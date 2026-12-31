package app.tinystride.core

import java.io.File
import java.nio.file.Files
import java.time.Instant
import kotlin.system.measureNanoTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The same cases as SyncTests.swift, and the stories the iPhone's code acted out first. */
class SyncTest {
    private val day = "2026-12-31"

    /** Its saved data goes through the real file format at every step. */
    internal class Phone(var data: AppData, device: String, private val skew: Long = 0, private: Boolean = true) {
        var state = SyncState("a", "a@example.com", device, includePrivate = private)
        val now: Instant = Instant.ofEpochSecond(1_798_700_000)
        fun reopen() {
            data = Codec.decode(Codec.encode(data))
            state = SyncState.decode(state.encoded())
        }
        fun sync(drive: SyncDrive) {
            data = data.copyForChange()
            SyncEngine.join(SyncEngine.fetch(state, drive), state, data, now.plusSeconds(skew))
            // What was just written must read back as exactly the same thing, or phones would answer each other for ever.
            val a = SyncView(data, state.includePrivate)
            val b = SyncView(state.record, state.includePrivate)
            assertEquals(a.items, b.items)
            assertEquals(a.notes, b.notes)
            assertEquals(a.fields.filterKeys { it !in a.held }, b.fields.filterKeys { it !in a.held })
            reopen()
            SyncEngine.send(state, drive)
            reopen()
        }
        val view get() = SyncView(data, state.includePrivate)
        fun water(day: String) = DayIndex(data).manualTotal(data.habit(HabitKind.water)!!.id, day)
        fun glass(day: String) { data.logGlassOfWater(day, LogSource.app, now.plusSeconds(skew)) }
        fun undoWater(day: String) = data.undoLast(data.habit(HabitKind.water)!!.id, day)
        fun total(id: String, day: String) = DayIndex(data).manualTotal(id, day)
        fun add(name: String, input: InputType = InputType.tick) = data.addCustomHabit(name, "star", HabitColor.green, input, 10.0, "")!!
    }

    private class Pair(val x: Phone, val y: Phone, val drive: FakeDrive) {
        val phones get() = listOf(x, y)
        fun both() {
            for (p in listOf(x, y, x)) p.sync(drive)
            assertEquals(x.view.items, y.view.items)
            assertEquals(x.view.notes, y.view.notes)
            val held = x.view.held + y.view.held
            assertEquals(x.view.fields.filterKeys { it !in held }, y.view.fields.filterKeys { it !in held })
        }
    }

    private fun pair(a: AppData = Defaults.newData(), b: AppData = Defaults.newData(), skew: Long = 0, private: Boolean = true) =
        Pair(Phone(a, "aaaaaaaaaaaa", private = private), Phone(b, "bbbbbbbbbbbb", skew, private), FakeDrive()).also { it.both() }

    // MARK: Stories

    @Test fun storiesEndTheSameAsOnTheIPhone() {
        val text = javaClass.getResourceAsStream("/golden/sync-stories.txt")!!.readBytes().decodeToString()
        val stories = text.split("story ").drop(1)
        assertTrue(stories.size >= 20)
        stories.parallelStream().forEach { story ->
            val (lines, ends) = story.substringAfter("\n").split("\nends\n")
            val root = Files.createTempDirectory("story").toFile()
            try {
                SyncScenario.act(lines.split("\n").mapIndexed { i, l -> i to l }, root)
                assertEquals(ends.trimEnd(), SyncScenario.show(root).joinToString("\n"), lines)
            } finally {
                root.deleteRecursively()
            }
        }
    }

    // MARK: Everyday use

    @Test fun glassesAddUpAndUndoneOnesStayAway() = pair(skew = -7200).run {
        x.glass(day); x.glass(day); y.glass(day)
        both()
        assertEquals(750.0, x.water(day))
        y.undoWater(day)
        x.glass(day)
        repeat(4) { both() }
        assertEquals(750.0, x.water(day))
        assertEquals(750.0, y.water(day))
        drive.failAfterWrites = 0   // nothing changed, so nothing is sent
        both()
    }

    @Test fun oneTickAndTypedTotals() = pair().run {
        val h = x.add("Stretch")
        val r = x.add("Read", InputType.count)
        both()
        x.data.toggleTick(h.id, day); y.data.toggleTick(h.id, day)
        x.data.setTotal(r.id, day, 12.0); y.data.setTotal(r.id, day, 20.0)
        y.data.logs = y.data.logs.map { if (it.habitID == r.id) it.copy(time = it.time.plusSeconds(60)) else it }
        y.data.log(r.id, 1.0, day)
        both()
        assertEquals(1, x.data.logs.count { it.habitID == h.id })
        assertEquals(21.0, x.total(r.id, day))
        y.data.toggleTick(h.id, day)
        x.data.setTotal(r.id, day, 5.0)
        both()
        assertEquals(0, x.data.logs.count { it.habitID == h.id })
        assertEquals(5.0, y.total(r.id, day))
        assertEquals(1, y.data.reminders.count { it.habitID == h.id })
    }

    @Test fun editsDeletesAndArchive() = pair(skew = 3600).run {
        val h = x.add("Read")
        val g = x.add("B")
        x.data.toggleTick(g.id, "2026-12-30")
        both()
        x.data.updateHabit(h.id) { it.copy(name = "Read slowly") }
        y.data.updateHabit(h.id) { it.copy(goal = 25.0, schedule = HabitSchedule.on(setOf(2, 4))) }
        both()
        for (p in phones) p.data.habits.first { it.id == h.id }.let {
            assertEquals("Read slowly", it.name)
            assertEquals(25.0, it.goal)
            assertEquals(HabitSchedule.on(setOf(2, 4)), it.schedule)
        }
        // An edit made after seeing the other phone's wins, even with a clock an hour behind it.
        x.data.updateHabit(h.id) { it.copy(goal = 7.0) }
        both()
        assertEquals(7.0, y.data.habits.first { it.id == h.id }.goal)
        x.data.deleteHabit(h.id)
        y.data.toggleTick(h.id, day)
        y.data.archiveHabit(g.id)
        both(); both()
        for (p in phones) {
            assertTrue(p.data.habits.none { it.id == h.id })
            assertTrue(p.data.logs.none { it.habitID == h.id })
            assertTrue(p.data.habits.first { it.id == g.id }.archived)
            assertEquals(1, p.data.logs.count { it.habitID == g.id })
        }
    }

    @Test fun notesFromBothPhonesAreKept() = pair().run {
        val ex = x.data.habit(HabitKind.exercise)!!.id
        val ey = y.data.habit(HabitKind.exercise)!!.id
        x.data.toggleTick(ex, day)
        x.data.setNote(ex, day, "Ran")
        both()
        assertEquals("Ran", y.data.note(ey, day))
        x.data.setNote(ex, day, "Ran 5 km"); y.data.setNote(ey, day, "Knee was fine")
        both()
        assertEquals(setOf("Ran 5 km", "Knee was fine"), x.data.note(ex, day)!!.split("\n").toSet())
        y.data.setNote(ey, day, "Ran 5 km, knee fine")
        x.data.toggleTick(ex, day)
        both()
        for ((p, id) in listOf(x to ex, y to ey)) {
            assertEquals("Ran 5 km, knee fine", p.data.note(id, day))
            assertEquals(0.0, p.total(id, day))
        }
        y.data.setNote(ey, day, "")
        both()
        assertNull(x.data.note(ex, day))
    }

    @Test fun stepsAndSleepStayOnTheirPhone() {
        val a = Defaults.newData()
        a.habits = a.habits.map { if (it.kind == HabitKind.water) it else it.copy(source = HabitSource.health) }
        a.setSnapshot(a.habit(HabitKind.steps)!!.id, day, 9999.0)
        a.setSnapshot(a.habit(HabitKind.exercise)!!.id, day, 77.0, workout = true)
        a.setSnapshot(a.habit(HabitKind.sleep)!!.id, day, 6.5)
        a.setTotal(a.habit(HabitKind.steps)!!.id, "2026-12-01", 4321.0)
        // What the phone read is written down as logged when it stops reading; that still isn't sent.
        a.typeByHand(HabitKind.exercise)
        assertEquals(1.0, DayIndex(a).manualTotal(a.habit(HabitKind.exercise)!!.id, day))
        pair(a).run {
            assertTrue(y.data.snapshots.isEmpty() && y.data.logs.isEmpty())
            assertEquals(HabitSource.manual, y.data.habit(HabitKind.steps)!!.source)
            for ((_, raw) in drive.files.values) for (secret in listOf("9999", "77", "4321", "6.5")) assertFalse(":$secret" in raw.decodeToString())
            y.data.updateHabit(y.data.habit(HabitKind.steps)!!.id) { it.copy(goal = 11_000.0) }
            both()
            assertEquals(11_000.0, x.data.habit(HabitKind.steps)!!.goal)
            assertEquals(HabitSource.health, x.data.habit(HabitKind.steps)!!.source)
            assertEquals(3, x.data.snapshots.size)
        }
    }

    // MARK: The first link

    @Test fun firstLinkJoinsTwoUsedPhones() {
        val a = Defaults.newData()
        val b = Defaults.newData()
        a.updateHabit(a.habit(HabitKind.water)!!.id) { it.copy(goal = 3000.0) }
        b.updateHabit(b.habit(HabitKind.steps)!!.id) { it.copy(goal = 6000.0) }
        for ((d, day, n) in listOf(Triple(a, "2026-12-30", 1), Triple(a, "2026-12-29", 1), Triple(b, "2026-12-30", 1), Triple(b, "2026-12-29", 2))) repeat(n) { d.logGlassOfWater(day, LogSource.app) }
        val ra = a.addCustomHabit("Read", "book", HabitColor.green, InputType.tick, 1.0, "")!!
        val rb = b.addCustomHabit(" read", "star", HabitColor.red, InputType.tick, 1.0, "")!!
        val only = b.addCustomHabit("Yoga", "star", HabitColor.red, InputType.tick, 1.0, "")!!
        a.toggleTick(ra.id, "2026-12-28"); b.toggleTick(rb.id, "2026-12-27")
        pair(a, b).run {
            for (p in phones) {
                assertEquals(250.0, p.water("2026-12-30"))   // the same on both: counted once
                assertEquals(750.0, p.water("2026-12-29"))   // different: all kept
                assertEquals(3000.0, p.data.habit(HabitKind.water)!!.goal)
                assertEquals(6000.0, p.data.habit(HabitKind.steps)!!.goal)
                assertEquals(setOf(ra.id, only.id), p.data.habits.filter { it.kind == HabitKind.custom }.map { it.id }.toSet())
                assertEquals(setOf("2026-12-28", "2026-12-27"), p.data.logs.filter { it.habitID == ra.id }.map { it.day }.toSet())
            }
            assertEquals(2, y.data.reminders.count { it.kind == ReminderKind.habit })
        }
    }

    @Test fun theSameBackupOnBothDoublesNothing() {
        val raw = javaClass.getResourceAsStream("/golden/busy-backup.json")!!.readBytes().decodeToString()
        val a = Backup.read(raw)
        val before = SyncView(a, true)
        pair(a, Backup.restore(Backup.read(raw), Defaults.newData())).run {
            for (p in phones) {
                assertEquals(before.items, p.view.items)
                assertEquals(before.fields, p.view.fields)
                assertEquals(a.logs.size, p.data.logs.size)
                assertEquals(Backup.read(raw).medicines.medicines.map { it.stock }, p.data.medicines.medicines.map { it.stock })
            }
        }
        val c = Defaults.newData()
        repeat(5) { c.logGlassOfWater("2026-12-20", LogSource.app) }
        val d = Defaults.newData().also { CSVImport.merge(CSVExport.make(c), it) }
        pair(c, d).run { for (p in phones) assertEquals(1250.0, p.water("2026-12-20")) }
    }

    // MARK: Data that lost its link

    @Test fun aFreshStartOrAnOlderVersionDeletesNothing() = pair().run {
        repeat(4) { x.glass(day) }
        val h = x.add("A")
        both()
        y.data = Defaults.newData()     // what the app loads when its file can't be read
        both()
        assertEquals(1000.0, y.water(day))
        assertNotNull(y.data.habits.firstOrNull { it.id == h.id })
        y.glass(day)
        y.data.syncLink = null          // an older version of the app saved the file
        x.glass(day)
        both()
        for (p in phones) assertEquals(1500.0, p.water(day))
    }

    @Test fun restoringBringsBackAndKeepsNewer() = pair().run {
        val h = x.add("Old name")
        x.data.toggleTick(h.id, "2026-12-20")
        x.glass("2026-12-20")
        both()
        val backup = Backup.make(x.data)
        assertNull(Backup.read(backup).syncLink)
        x.data.deleteHabit(h.id)
        y.glass(day)
        both()
        assertTrue(y.data.habits.none { it.id == h.id })
        x.data = Backup.restore(Backup.read(backup), x.data)
        both()
        for (p in phones) {
            assertEquals("Old name", p.data.habits.first { it.id == h.id }.name)
            assertEquals(1, p.data.logs.count { it.habitID == h.id })
            assertEquals(250.0, p.water("2026-12-20"))
            assertEquals(250.0, p.water(day))
        }
        x.data.setTotal(x.data.habit(HabitKind.water)!!.id, "2026-12-20", 2000.0)
        both()
        x.data = Backup.restore(Backup.read(backup), x.data)
        both()
        assertEquals(2000.0, y.water("2026-12-20"))
    }

    // MARK: Medicines and Cycle

    @Test fun dosesAndStock() = pair(skew = 500).run {
        val slot = TimeOfDay(8)
        val late = TimeOfDay(20, 30)
        val m = Medicine(name = "Dolo", times = listOf(slot, late), startDay = "2026-12-01", stock = 20.0, courseDays = 60)
        x.data.medicines.medicines = listOf(m)
        both()
        fun med(p: Phone) = p.data.medicines.medicine(m.id)!!
        assertEquals(20.0, med(y).stock)
        assertFalse(med(y).remind)
        assertTrue(med(x).remind)
        x.data.medicines.mark(m.id, day, slot, DoseMark.taken); y.data.medicines.mark(m.id, day, slot, DoseMark.taken)
        y.data.medicines.mark(m.id, day, late, DoseMark.taken)
        both()
        for (p in phones) { assertEquals(2, p.data.medicines.doses.size); assertEquals(18.0, med(p).stock) }
        x.data.medicines.undo(m.id, day, slot)
        y.data.medicines.refill(m.id, 10.0)
        both()
        for (p in phones) { assertNull(p.data.medicines.log(m.id, day, slot)); assertEquals(29.0, med(p).stock) }
        x.data.medicines.mark(m.id, day, slot, DoseMark.skipped)
        x.data.medicines.medicines = listOf(med(x).copy(courseDays = null, stock = null))
        both()
        assertEquals(DoseMark.skipped, y.data.medicines.log(m.id, day, slot)?.mark)
        assertNull(med(y).stock)
        assertNull(med(y).courseDays)
        y.data.medicines = MedicineData()
        x.data.medicines.mark(m.id, "2027-01-01", slot, DoseMark.taken)
        both()
        assertEquals(MedicineData(), x.data.medicines)
    }

    @Test fun cycleTravelsAndWhatHealthFilledInStays() {
        val a = Defaults.newData()
        a.cycle.enabled = true; a.cycle.requireFaceID = true; a.cycle.syncHealth = true
        a.cycle.set(CycleDay("2026-11-30", Flow.heavy, source = CycleSource.health))
        a.cycle.healthTemperatures = mapOf("2026-11-29" to 36.61)
        a.cycle.startPeriod("2026-12-28", day)
        a.cycle.set(CycleDay("2026-12-10", symptoms = setOf(CycleSymptom.tired, CycleSymptom.acne), note = "x", lhTest = LHTest.positive, temperature = 36.5))
        pair(a).run {
            assertTrue(y.data.cycle.enabled && y.data.cycle.requireFaceID && !y.data.cycle.syncHealth)
            assertNull(y.data.cycle.entry("2026-11-30"))
            assertEquals(x.data.cycle.entry("2026-12-10"), y.data.cycle.entry("2026-12-10"))
            assertTrue(drive.files.values.none { "36.61" in it.second.decodeToString() })
            y.data.cycle.removePeriod("2026-12-29")
            y.data.cycle.set(CycleDay("2026-11-30", symptoms = setOf(CycleSymptom.cramps)))
            both()
            assertEquals(CycleDay("2026-11-30", Flow.heavy, setOf(CycleSymptom.cramps), source = CycleSource.health), x.data.cycle.entry("2026-11-30"))
            assertEquals(1, x.data.cycle.days.count { it.flow != null })
        }
    }

    @Test fun privateSwitch() = pair(private = false).run {
        x.data.medicines.medicines = listOf(Medicine(name = "Secretol", times = listOf(TimeOfDay(8)), startDay = "2026-12-01", stock = 9.0))
        both()
        fun leaked() = drive.files.values.any { (name, raw) -> "p-" in name || "ecretol" in raw.decodeToString() }
        assertFalse(leaked())
        x.state.includePrivate = true
        for (p in listOf(x, y, x)) p.sync(drive)
        assertTrue(leaked() && y.data.medicines.medicines.isEmpty())
        y.data.medicines.medicines = listOf(Medicine(name = "secretol ", times = listOf(TimeOfDay(8)), startDay = "2026-12-05"),
            Medicine(name = "Other", times = listOf(TimeOfDay(9)), startDay = "2026-12-05"))
        y.data.medicines.mark(y.data.medicines.medicines[0].id, day, TimeOfDay(8), DoseMark.taken)
        y.state.includePrivate = true
        both()
        assertEquals(setOf("Secretol", "Other"), x.data.medicines.medicines.map { it.name }.toSet())
        assertEquals(1, x.data.medicines.doses.size)
        // Turning it off on one phone removes them from Drive and stops both; what's on the phones stays.
        SyncEngine.deleteCopy(drive, onlyPrivate = true)
        x.state.forgetPrivate()
        assertEquals(SyncProblem.privateCopyDeleted, assertFailsWith<SyncFailure> { y.sync(drive) }.problem)
        y.state.forgetPrivate()
        both()
        assertFalse(leaked())
        assertEquals(2, y.data.medicines.medicines.size)
    }

    // MARK: Drive's bad days

    @Test fun deletingTheCopyStopsTheOtherPhone() = pair().run {
        y.glass(day)
        both()
        SyncEngine.deleteCopy(drive)
        assertEquals(SyncProblem.copyDeleted, assertFailsWith<SyncFailure> { y.sync(drive) }.problem)
        assertTrue(drive.files.isEmpty())
        x.state = SyncState("a", "", "cccccccccccc")
        y.state = SyncState("a", "", "dddddddddddd")
        both()
        for (p in phones) assertEquals(250.0, p.water(day))
    }

    @Test fun stoppingHalfWayLosesNothing() = pair().run {
        x.glass(day); x.glass("2026-11-05"); x.glass("2026-10-05")
        x.add("A")
        for (n in 0 until 4) {
            drive.failAfterWrites = n
            try { x.sync(drive) } catch (e: FakeDrive.Offline) { x.reopen() }
            drive.failAfterWrites = null
            y.sync(drive)
            y.glass(day)
        }
        both()
        assertEquals(250.0 * 5, x.water(day))
        assertEquals(250.0, y.water("2026-10-05"))
        assertEquals(1, y.data.customHabitCount)
    }

    @Test fun twoPhonesWithTheSameName() = pair().run {
        x.glass(day)
        x.sync(drive)
        val z = Phone(x.data.copyForChange(), "aaaaaaaaaaaa").also { it.state = SyncState.decode(x.state.encoded()) }
        z.glass(day); x.glass(day)
        repeat(3) { z.sync(drive); x.sync(drive) }
        assertNotEquals(z.state.device, x.state.device)
        assertEquals(750.0, x.water(day))
        assertEquals(750.0, z.water(day))
    }

    @Test fun damagedNewerAndUnknown() = pair().run {
        drive.files["bad"] = "tinystride_main_eeeeeeeeeeee.json" to "{\"format\":".toByteArray()
        drive.files["else"] = "holiday.json" to "{}".toByteArray()
        val r = SyncRecord()
        r.items["q/2026-12-31/zz"] = SyncItem(1, SyncValue.of(Codec.json.parseToJsonElement("{\"a\":[1.5,null,true,\"é\"]}")))
        r.fields["h/water/sparkle"] = SyncField(SyncClock.stamp(5, 0, "ffffffffffff"), SyncValue.Str("yes"))
        for ((part, rec) in SyncFile.split(r, true)) drive.create(SyncFile.name(part, "ffffffffffff"), SyncFile("ffffffffffff", part, rec).encoded())
        x.glass(day)
        both(); both()
        assertEquals(250.0, y.water(day))
        for (p in phones) {
            assertEquals(r.items["q/2026-12-31/zz"], p.state.record.items["q/2026-12-31/zz"])
            assertEquals(r.fields["h/water/sparkle"], p.state.record.fields["h/water/sparkle"])
        }
        drive.files["new"] = "tinystride_main_abcabcabcabc.json" to "{\"format\":\"app.tinystride.sync\",\"version\":2,\"x\":[]}".toByteArray()
        assertEquals(SyncProblem.newerVersion, assertFailsWith<SyncFailure> { y.sync(drive) }.problem)
        assertEquals(250.0, y.water(day))
    }

    // MARK: Speed

    @Test fun twoYearsStayQuickAndSmall() {
        val a = SpeedTest().twoYears()
        val drive = FakeDrive()
        val x = Phone(a, "aaaaaaaaaaaa")
        val y = Phone(Defaults.newData(), "bbbbbbbbbbbb")
        for (p in listOf(x, y, x)) p.sync(drive)
        assertEquals(a.logs.size, y.data.logs.size)
        println("two years: ${a.logs.size} entries, ${drive.files.size} files, ${drive.files.values.sumOf { it.second.size } / 1024} KB on the server, largest ${drive.files.values.maxOf { it.second.size } / 1024} KB")
        x.glass(day)
        val before = drive.files.mapValues { it.value.second }
        repeat(3) { SyncEngine.join(SyncEngine.Incoming(), x.state, x.data, x.now) }
        val ms = measureNanoTime { SyncEngine.join(SyncEngine.Incoming(), x.state, x.data, x.now) } / 1e6
        SyncEngine.send(x.state, drive)
        val sent = drive.files.filter { before[it.key] !== it.value.second }.values.sumOf { it.second.size }
        println("one glass: joined in %.0f ms, %d KB sent".format(ms, sent / 1024))
        assertTrue(ms < 600)
        assertTrue(sent < 120 * 1024)
    }

    @Test fun filesOfAPhoneGoneForHalfAYearAreTidiedAway() = pair().run {
        y.glass(day)
        both()
        fun devices() = drive.files.values.map { SyncFile.parse(it.first)!!.device }.toSet()
        fun tidy(now: String) = SyncEngine.tidy(x.state, SyncEngine.fetch(x.state, drive), drive, DayKey.start(now)!!)
        for (id in drive.files.keys) drive.days[id] = "2026-12-31"
        tidy("2027-06-01")
        assertEquals(2, devices().size)
        // One of its files changed since: left alone until it's joined.
        val mine = drive.files.entries.first { it.value.first == "tinystride_main_bbbbbbbbbbbb.json" }
        x.state.seen += mine.key to "older"
        tidy("2027-08-01")
        assertEquals(1, drive.files.values.count { "bbbbbbbbbbbb" in it.first })
        x.state.seen += mine.key to syncHash(mine.value.second)
        tidy("2027-08-01")
        assertEquals(setOf("aaaaaaaaaaaa"), devices())
        // A new phone still gets all of it, and the old one is told and can join again.
        val z = Phone(Defaults.newData(), "cccccccccccc")
        z.sync(drive)
        assertEquals(250.0, z.water(day))
        assertEquals(SyncProblem.copyDeleted, assertFailsWith<SyncFailure> { y.sync(drive) }.problem)
        y.state = SyncState("a", "", "dddddddddddd", includePrivate = true)
        both()
        assertEquals(250.0, x.water(day))
    }
}
