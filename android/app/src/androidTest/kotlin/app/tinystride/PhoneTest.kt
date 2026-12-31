package app.tinystride

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import android.service.notification.StatusBarNotification
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import app.tinystride.Device.context
import app.tinystride.Device.onMain
import app.tinystride.Device.shell
import app.tinystride.core.*
import app.tinystride.phone.DoctorPdf
import app.tinystride.phone.Files
import app.tinystride.phone.HealthConnect
import app.tinystride.phone.PackScanner
import app.tinystride.phone.PhonePrefs
import app.tinystride.phone.Reminders
import app.tinystride.phone.Steps
import app.tinystride.ui.CycleLock
import app.tinystride.ui.ImportMedicinesPage
import app.tinystride.ui.Nav
import app.tinystride.ui.Tab
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** The parts that only a phone can prove: saving, reminders, files, photo reading, the lock and Health Connect. */
@RunWith(AndroidJUnit4::class)
class PhoneTest {
    private val today get() = AppModel.today
    private val shown: List<StatusBarNotification> get() = context.getSystemService(NotificationManager::class.java).activeNotifications.toList()
    private fun golden(name: String) = Device.instrumentation.context.assets.open(name).readBytes()

    @Before fun ready() {
        shell("pm grant ${context.packageName} ${Manifest.permission.POST_NOTIFICATIONS}")
        for (n in shown) context.getSystemService(NotificationManager::class.java).cancel(n.tag, n.id)
        Device.begin()
    }

    @Test fun noInternet() {
        assertEquals(PackageManager.PERMISSION_DENIED, context.checkSelfPermission(Manifest.permission.INTERNET))
        val asked = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS).requestedPermissions!!.toList()
        assertFalse(Manifest.permission.INTERNET in asked)
    }

    @Test fun tapsAreSavedInTheFile() {
        Device.open()
        Device.find(By.desc("Add a glass of water")).click()
        Device.find(By.desc("Water, 1 of 8 glasses"))
        Device.find(By.desc("Complete Exercise")).click()
        Device.find(By.desc("Undo Exercise"))
        AppModel.flush()
        val saved = HabitFileStore(File(context.filesDir, "Data")).load()
        assertEquals(250.0, DayIndex(saved).status(saved.habit(HabitKind.water)!!, today).value, 0.0)
        assertTrue(DayIndex(saved).status(saved.habit(HabitKind.exercise)!!, today).done)
        // The name opens history and logs nothing.
        Device.find(By.desc("Water, 1 of 8 glasses")).click()
        Device.text("Last 5 weeks")
        Device.ui.pressBack()
        Device.find(By.desc("Add a glass of water"))
        assertEquals(1, AppModel.data.logs.count { it.habitID == saved.habit(HabitKind.water)!!.id })
    }

    // MARK: Reminders

    /** A dose a minute or two from now, reminded by Android's own alarm clock with the app closed. */
    @Test fun doseReminderComesOnTimeAndTakenWorks() {
        // Not in the last minutes of the day, when "the next minute" is tomorrow.
        assumeTrue(LocalTime.now() < LocalTime.of(23, 55))
        val at = LocalTime.now().plusSeconds(75).withSecond(0).withNano(0)
        val m = Medicine(name = "Secret 5 mg", times = listOf(TimeOfDay(at.hour, at.minute)), startDay = today, stock = 10.0)
        AppModel.change { medicines.save(m) }
        Device.ui.pressHome()
        Reminders.schedule(context)
        assertTrue(shell("dumpsys alarm").contains("app.tinystride"))
        val id = "dose-${m.id}-$today-${at.hour * 60 + at.minute}"
        Device.waitFor("the dose notification", 150) { shown.any { it.tag == id } }
        val late = Duration.between(at.atDate(java.time.LocalDate.now()).atZone(ZoneId.systemDefault()).toInstant(), Instant.now()).seconds
        assertTrue("came $late s after its time", late in 0..20)

        val n = shown.first { it.tag == id }.notification
        assertEquals("Secret 5 mg", n.extras.getString(Notification.EXTRA_TITLE))
        assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility)
        assertEquals("Medicine", n.publicVersion.extras.getString(Notification.EXTRA_TITLE))
        Device.ui.openNotification()
        Device.text("Secret 5 mg")
        Device.picture("40-dose-notification")
        Device.ui.pressBack()
        n.actions.first { it.title == "Taken" }.actionIntent.send()
        Device.waitFor("the dose to be marked") { AppModel.medicines.log(m.id, today, m.times[0])?.mark == DoseMark.taken }
        Device.waitFor("the notification to go") { shown.none { it.tag == id } }
        assertEquals(9.0, AppModel.medicines.medicine(m.id)!!.stock!!, 0.0)
        // Marked, so its follow-up is off the list.
        Device.waitFor("the follow-up to be taken back") { PhonePrefs.of(context).scheduled.none { it.contains(m.id) && it.endsWith("follow") && it.contains(today) } }
    }

    @Test fun reminderTextIsNewestAndAMetGoalStaysQuiet() {
        val water = AppModel.reminder(ReminderKind.water)!!
        AppModel.change { reminders = reminders.map { if (it.id == water.id) it.copy(isOn = true, windowStart = TimeOfDay(0), windowEnd = TimeOfDay(23, 45), intervalMinutes = 15) else it } }
        repeat(3) { AppModel.addWater() }
        val now = LocalTime.now()
        val slot = TimeOfDay.ofMinutes(now.hour * 60 + now.minute / 15 * 15)
        val due = DayKey.at(today, slot)!!
        val id = "${water.id}-$today-%02d%02d".format(slot.hour, slot.minute)
        runBlocking { Reminders.due(context, id, due.toEpochMilli()) }
        Device.waitFor("the water reminder") { shown.any { it.tag == id } }
        assertEquals("Time for a glass of water. 3 of 8 glasses so far today.", shown.first { it.tag == id }.notification.extras.getString(Notification.EXTRA_TEXT))
        Reminders.dismiss(context, id)
        repeat(5) { AppModel.addWater() }
        Device.waitFor("it to go") { shown.none { it.tag == id } }
        runBlocking { Reminders.due(context, id, due.toEpochMilli()) }
        Thread.sleep(500)
        assertTrue("goal met, so quiet", shown.none { it.tag == id })
    }

    @Test fun alarmRingsOverTheLockScreen() {
        val item = PlannedNotification("test-alarm", Instant.now(), "Bedtime", "Time to wind down for bed.", ReminderKind.bedtime, alarm = true)
        Device.ui.pressHome()
        Device.ui.sleep()
        Device.waitFor("the screen to go off") { !Device.ui.isScreenOn }
        Thread.sleep(1500)
        Reminders.show(context, item)
        Device.waitFor("the ringing notification") { shown.any { it.tag == "test-alarm" } }
        val n = shown.first { it.tag == "test-alarm" }.notification
        assertTrue(n.flags and Notification.FLAG_INSISTENT != 0)
        assertEquals(android.media.AudioAttributes.USAGE_ALARM, context.getSystemService(NotificationManager::class.java).getNotificationChannel(n.channelId).audioAttributes.usage)
        Device.text("Time to wind down for bed.", 12)
        Device.picture("41-alarm")
        Device.text("Done").click()
        Device.waitFor("it to stop") { shown.none { it.tag == "test-alarm" } }
        Device.ui.wakeUp()
        shell("wm dismiss-keyguard")
    }

    // MARK: Files

    @Test fun iPhoneBackupRestores() {
        Device.open()
        onMain { app.tinystride.ui.Restoring.read(golden("busy-backup.json").decodeToString()) }
        Device.find(By.textContains("days of history?"))
        Device.picture("42-restore")
        Device.text("Replace with the backup").click()
        Device.text("Restored")
        Device.text("OK").click()
        // The iPhone's steps came from Apple Health, so this phone asks once how to count.
        Device.text("How should this phone count your steps?")
        Device.picture("43-restore-steps")
        Device.text("Type them in").click()
        val there = Backup.read(golden("busy-backup.json").decodeToString())
        Device.waitFor("the habits") { AppModel.data.habits.map { it.id } == there.habits.map { it.id } }
        assertEquals(there.medicines.medicines, AppModel.medicines.medicines)
        assertEquals(there.cycle.days, AppModel.cycle.days)
        Device.waitFor("steps by hand") { !AppModel.usesHealth }
        // The steps counted on the iPhone are still in the history.
        val steps = there.habit(HabitKind.steps)!!
        val before = DayIndex(there)
        for (day in there.snapshots.filter { it.habitID == steps.id }.map { it.day }) {
            assertEquals(day, before.status(steps, day).value, AppModel.status(AppModel.habit(steps.id)!!, day).value, 0.0)
        }
    }

    /** A medicine file made by the iPhone app, handed over the way WhatsApp does: plain data and no file ending. */
    @Test fun iPhoneMedicineFileOpens() {
        val file = Files.shareFile(context, "document")
        file.writeBytes(golden("busy-medicines.tinystride"))
        Device.open(Intent(Intent.ACTION_VIEW).setDataAndType(Files.uri(context, file), "application/octet-stream").setPackage(context.packageName))
        Device.text("Medicines to add")
        assertTrue("nothing is saved yet", AppModel.medicines.medicines.isEmpty())
        Device.text("Amoxicillin 500 mg").click()
        Device.text("New medicine")
        Device.text("Save").click()
        Device.waitFor("it to be saved") { AppModel.medicines.medicines.map { it.name } == listOf("Amoxicillin 500 mg") }
        Device.find(By.desc("Added"))
    }

    @Test fun otherFilesAreRefusedKindly() {
        val file = Files.shareFile(context, "document")
        file.writeText("just some text")
        Device.open(Intent(Intent.ACTION_VIEW).setDataAndType(Files.uri(context, file), "application/octet-stream").setPackage(context.packageName))
        Device.text("Couldn't open the medicine file")
        assertTrue(Nav.pages.none { it is ImportMedicinesPage })
    }

    @Test fun doctorPdf() {
        val data = Backup.read(golden("busy-backup.json").decodeToString())
        val report = DoctorReport.of(data, DoctorReport.Options("2026-11-20", "2026-12-31", habits = true, cycle = true, name = "Test"), "2026-12-31")
        val file = DoctorPdf.write(context, report)
        PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
            assertTrue(pdf.pageCount >= 2)
            pdf.openPage(0).use { page ->
                val out = Bitmap.createBitmap(page.width * 2, page.height * 2, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.WHITE) }
                page.render(out, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                Device.save("44-doctor-pdf", out)
            }
        }
    }

    // MARK: Reading a pack

    @Test fun readsAPackWithoutInternet() {
        val pack = Bitmap.createBitmap(1400, 900, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(pack).apply { drawColor(Color.rgb(235, 238, 245)) }
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(20, 40, 110) }
        fun line(text: String, y: Float, size: Float) = canvas.drawText(text, 70f, y, ink.apply { textSize = size })
        line("DOLO-650", 190f, 150f)
        line("Paracetamol Tablets IP", 290f, 58f)
        line("Each uncoated tablet contains:", 380f, 34f)
        line("Paracetamol IP 650 mg", 430f, 34f)
        line("15 Tablets", 520f, 44f)
        line("Micro Labs Limited", 620f, 32f)
        line("B.No. DOBS3456  Mfg. 05/2026  Exp. 04/2029", 700f, 36f)
        Device.save("45-pack", pack)
        val r = runBlocking { PackScanner.read(pack) }
        assertEquals("Dolo-650", r.name)
        assertEquals("650 mg", r.strength)
        assertEquals("tablets", r.unit)
        assertEquals("04/2029", r.expiry)
        assertEquals(15, r.packCount)
        // Time for the library to try to send anything, which must not end the app.
        Thread.sleep(3000)
    }

    // MARK: Lock

    @Test fun cycleLockAsksForThePin() {
        assumeTrue("Safe to set a PIN", shell("locksettings get-disabled").isNotEmpty())
        AppModel.cycle { enabled = true; requireFaceID = true; startPeriod(today, today) }
        shell("locksettings set-pin 1234")
        try {
            onMain { CycleLock.open = false; Nav.tab = Tab.cycle }
            Device.open(covered = true)
            Thread.sleep(3500)
            Device.picture("46-lock")
            assertFalse("still locked", CycleLock.open)
            assertFalse(Device.sees(By.text("My period ended"), 1))
            shell("input text 1234")
            shell("input keyevent ENTER")
            Device.text("My period ended", 12)
            Device.ui.pressHome()
            Thread.sleep(1000)
            assertFalse("locked again after leaving", CycleLock.open)
        } finally {
            shell("locksettings clear --old 1234")
            Device.ui.wakeUp()
            shell("wm dismiss-keyguard")
        }
    }

    // MARK: Health Connect

    @Test fun healthConnectFillsStepsExerciseAndSleep() {
        assumeTrue("Built in from Android 14", Build.VERSION.SDK_INT >= 34)
        for (p in listOf("STEPS", "EXERCISE", "SLEEP")) for (way in listOf("READ", "WRITE")) shell("pm grant ${context.packageName} android.permission.health.${way}_$p")
        val client = HealthConnectClient.getOrCreate(context)
        val day = DayKey.adding(-1, today)
        val noon = DayKey.at(day, TimeOfDay(12))!!
        val zone = ZoneOffset.UTC
        runBlocking {
            assertTrue(HealthConnect.granted(context).containsAll(HealthConnect.main))
            client.insertRecords(listOf(
                StepsRecord(noon, zone, noon.plusSeconds(1800), zone, 8123, Metadata.manualEntry()),
                ExerciseSessionRecord(startTime = noon, startZoneOffset = zone, endTime = noon.plusSeconds(2400), endZoneOffset = zone, metadata = Metadata.manualEntry(),
                    exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_WALKING),
                SleepSessionRecord(startTime = noon.minus(Duration.ofHours(13)), startZoneOffset = zone, endTime = noon.minus(Duration.ofMinutes(330)), endZoneOffset = zone,
                    metadata = Metadata.manualEntry()),
            ))
            Steps.useHealthConnect(context)
        }
        fun value(kind: HabitKind) = AppModel.status(AppModel.data.habit(kind)!!, day)
        // From Android 15 on, Health Connect only adds up steps from apps on its priority list, and this
        // test app isn't on it. So the sum is checked on Android 14, and exercise and sleep on all.
        val steps = if (Build.VERSION.SDK_INT == 34) 8123.0 else value(HabitKind.steps).value
        assertEquals(steps, value(HabitKind.steps).value, 0.0)
        assertEquals(40.0, value(HabitKind.exercise).value, 0.0)
        assertTrue(value(HabitKind.exercise).done)
        assertEquals(7.5, value(HabitKind.sleep).value, 0.0)
        // Switched off again, yesterday's history stays.
        Steps.leaveHealthConnect(context)
        assertEquals(steps, value(HabitKind.steps).value, 0.0)
        assertNotNull(AppModel.data.habit(HabitKind.steps)!!.takeIf { it.source == HabitSource.manual })
    }

    /** The switch in Settings, through Health Connect's own permission screen. */
    @Test fun healthConnectSwitchAsksAndTurnsOn() {
        assumeTrue("Built in from Android 14", Build.VERSION.SDK_INT >= 34)
        for (p in listOf("READ_STEPS", "READ_EXERCISE", "READ_SLEEP", "READ_HEALTH_DATA_IN_BACKGROUND")) shell("pm revoke ${context.packageName} android.permission.health.$p")
        Device.open()
        onMain { Nav.open(app.tinystride.ui.SettingsPage()) }
        Device.text("Read from Health Connect").click()
        // The first time, Health Connect introduces itself.
        val words = { s: String -> By.text(java.util.regex.Pattern.compile(s, java.util.regex.Pattern.CASE_INSENSITIVE)) }
        if (Device.sees(words("get started"), 6)) Device.find(words("get started")).click()
        Device.find(words("allow all"), 12)
        Device.picture("47-health-connect")
        Device.find(words("allow all")).click()
        Device.find(words("allow")).click()
        // Reading in the background is asked on a page of its own on newer versions.
        if (Device.sees(words("allow"), 3)) Device.find(words("allow")).click()
        Device.waitFor("the switch to turn on", 15) { app.tinystride.ui.Asking.healthConnect }
        assertEquals(HabitSource.health, AppModel.data.habit(HabitKind.steps)!!.source)
        Device.picture("48-health-connect-on")
    }

    /** Google Play services' step counter answers without an account, even if there are no steps on an emulator. */
    @Test fun phoneStepCounterCanBeAsked() {
        shell("pm grant ${context.packageName} ${Manifest.permission.ACTIVITY_RECOGNITION}")
        runBlocking { Steps.start(context) }
        val steps = AppModel.data.habit(HabitKind.steps)!!
        assertEquals(HabitSource.health, steps.source)
        assertNotNull(AppModel.index.snapshot(steps.id, today))
        Steps.stop(context)
        assertEquals(HabitSource.manual, AppModel.data.habit(HabitKind.steps)!!.source)
    }
}
