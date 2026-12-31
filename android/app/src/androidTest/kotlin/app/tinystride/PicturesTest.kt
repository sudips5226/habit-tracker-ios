package app.tinystride

import android.graphics.Point
import androidx.test.ext.junit.runners.AndroidJUnit4
import app.tinystride.Device.onMain
import app.tinystride.Device.shell
import app.tinystride.core.AppData
import app.tinystride.core.CycleDay
import app.tinystride.core.DayKey
import app.tinystride.core.Demo
import app.tinystride.core.DoseMark
import app.tinystride.core.HabitKind
import app.tinystride.core.Medicine
import app.tinystride.core.PackReader
import app.tinystride.core.ReminderKind
import app.tinystride.core.TimeOfDay
import app.tinystride.core.habit
import app.tinystride.ui.*
import java.time.Instant
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith

/** Takes a picture of every screen with made-up data, for looking at by eye. */
@RunWith(AndroidJUnit4::class)
class PicturesTest {
    private val today = DayKey.key(Instant.now())

    private fun sample(): AppData = Demo.data(today).apply {
        val course = Medicine(name = "Amoxicillin 500 mg", times = listOf(TimeOfDay(8), TimeOfDay(18)), startDay = DayKey.adding(-2, today),
            unit = "capsules", stock = 5.0, courseDays = 7, expiry = "04/2029")
        medicines.save(course)
        for (d in -2..-1) for (t in course.times) medicines.mark(course.id, DayKey.adding(d, today), t, DoseMark.taken, DayKey.at(DayKey.adding(d, today), t)!!)
        medicines.mark(course.id, today, TimeOfDay(8), DoseMark.taken, DayKey.at(today, TimeOfDay(8, 5))!!)
        medicines.save(Medicine(name = "Ibuprofen 400 mg", times = listOf(TimeOfDay(9)), startDay = DayKey.adding(-20, today), courseDays = 5))
        settings = settings.copy(proUnlocked = true, onboarded = true)
        cycle.enabled = true
        cycle.requireFaceID = false
    }

    private fun shoot(name: String, tab: Tab = Tab.today, page: (() -> Page)? = null, scroll: Int = 0) {
        onMain {
            Nav.pages.clear()
            Nav.tab = tab
            page?.let { Nav.open(it()) }
        }
        Thread.sleep(1500)
        Device.picture(name)
        for (i in 1..scroll) {
            val w = Device.ui.displayWidth
            val h = Device.ui.displayHeight
            Device.ui.swipe(arrayOf(Point(w / 2, h * 3 / 4), Point(w / 2, h / 4), Point(w / 2, h / 4)), 25)
            Thread.sleep(500)
            Device.picture("$name-$i")
        }
    }

    @Test fun screens() {
        onMain {
            AppModel.demo(sample(), today)
            demoNow = DayKey.at(today, TimeOfDay(18, 10))
        }
        Device.open()
        val water = AppModel.data.habit(HabitKind.water)!!.id
        shoot("01-today", scroll = 1)
        shoot("02-insights", Tab.insights, scroll = 2)
        shoot("03-medicines", Tab.medicines, scroll = 1)
        shoot("04-cycle", Tab.cycle, scroll = 1)
        onMain { AppModel.change { reminders = reminders.map { if (it.kind == ReminderKind.water || it.kind == ReminderKind.bedtime) it.copy(isOn = true, ringsAsAlarm = it.kind == ReminderKind.bedtime) else it } } }
        shoot("05-reminders", Tab.reminders, scroll = 2)
        shoot("06-settings", page = { SettingsPage() }, scroll = 3)
        onMain { app.tinystride.phone.Syncing.pretend(app.tinystride.core.SyncKeeper.Status("asha@example.com", true, "7KQ2M4XW9PC0DE5TART1", Instant.now())) }
        shoot("40-sync", page = { SyncPage() }, scroll = 1)
        shoot("41-code", page = { SyncCodePage() })
        shoot("42-type-code", page = { TypeCodePage() })
        onMain { app.tinystride.phone.Syncing.pretend(app.tinystride.core.SyncKeeper.Status()) }
        shoot("43-sync-off", page = { SyncPage() })
        shoot("07-water-history", page = { HabitDetailPage(water) }, scroll = 1)
        shoot("08-new-habit", page = { AddHabitPage() }, scroll = 1)
        shoot("09-medicine-form", page = { MedicineEditorPage(AppModel.medicines.medicines.first { it.name.startsWith("Amox") }) }, scroll = 2)
        shoot("10-from-photo", page = { MedicineEditorPage(blankMedicine().copy(name = "Dolo-650", expiry = "04/2029"), true,
            PackReader.Reading("Dolo-650", listOf("Paracetamol", "Micro"), "650 mg", "tablets", 15, "04/2029", 9)) })
        shoot("11-share-medicines", page = { ShareMedicinesPage() })
        shoot("12-open-medicines", page = { ImportMedicinesPage(AppModel.medicines.medicines) })
        shoot("13-month", page = { MonthPage() }, scroll = 1)
        shoot("14-week", page = { LookBackPage() }, scroll = 1)
        shoot("15-doctor", page = { DoctorPage() })
        shoot("16-log-day", Tab.cycle, { DayLogPage(today) }, scroll = 1)
        shoot("17-cycle-settings", Tab.cycle, { CycleSettingsPage() })
        shoot("18-welcome", page = { WelcomePage() }, scroll = 1)
        shoot("19-pro", page = { PaywallPage() })

        shell("cmd uimode night yes")
        Thread.sleep(1500)
        shoot("20-dark-today")
        shoot("21-dark-insights", Tab.insights)
        shoot("22-dark-medicines", Tab.medicines)
        shoot("23-dark-cycle", Tab.cycle)
        shoot("24-dark-reminders", Tab.reminders)
        shoot("25-dark-settings", page = { SettingsPage() })
        shell("cmd uimode night no")

        shell("settings put system font_scale 1.3")
        Thread.sleep(1500)
        shoot("30-large-today", scroll = 1)
        shell("settings put system font_scale 2.0")
        Thread.sleep(1500)
        shoot("31-huge-today", scroll = 2)
        shoot("32-huge-medicines", Tab.medicines)
        shoot("33-huge-insights", Tab.insights)
        shoot("34-huge-cycle", Tab.cycle, { DayLogPage(today) })
        shoot("35-huge-reminders", Tab.reminders)
    }

    @After fun back() {
        shell("cmd uimode night no")
        shell("settings put system font_scale 1.0")
    }
}
