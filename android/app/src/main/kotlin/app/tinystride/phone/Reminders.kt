package app.tinystride.phone

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import app.tinystride.AppModel
import app.tinystride.MainActivity
import app.tinystride.R
import app.tinystride.core.DayKey
import app.tinystride.core.DoseMark
import app.tinystride.core.DoseRef
import app.tinystride.core.DoseState
import app.tinystride.core.PlannedNotification
import app.tinystride.core.ReminderKind
import app.tinystride.core.ReminderPlanner
import app.tinystride.widget.Widgets
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Turns the planner's list into alarms, and an alarm that goes off into a notification.
 * Everything stays on the phone: no push server.
 */
object Reminders {
    private const val channelReminders = "reminders"
    private const val channelMedicine = "medicine"
    private const val channelAlarms = "alarms"
    /** Not a reminder: wakes the widgets at midnight and when a dose becomes due. */
    private const val refreshId = "refresh"

    /** Alarms are gone after a restart or a force stop, so the first pass in each process sets them all. */
    private var setThisRun = false

    fun makeChannels(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        fun channel(id: String, name: String, about: String, importance: Int) =
            NotificationChannel(id, name, importance).apply { description = about }
        val alarm = channel(channelAlarms, "Alarms", "Reminders set to ring as an alarm.", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 400, 600, 400)
        }
        manager.createNotificationChannels(listOf(
            channel(channelMedicine, "Medicines", "Your dose times.", NotificationManager.IMPORTANCE_HIGH),
            channel(channelReminders, "Reminders", "Steps, water, habits and the other reminders you turn on.", NotificationManager.IMPORTANCE_HIGH),
            alarm,
        ))
    }

    fun allowed(context: Context): Boolean = NotificationManagerCompat.from(context).areNotificationsEnabled()

    /** Without this Android may move a reminder by some minutes. */
    fun exactAllowed(context: Context): Boolean = context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    // MARK: Setting the alarms

    private fun intent(context: Context, id: String, time: Long = 0) =
        Intent(context, ReminderReceiver::class.java).setAction(ReminderReceiver.due)
            .setData(Uri.fromParts("tinystride", id, null)).putExtra("time", time)

    private fun pending(context: Context, id: String, time: Long, flags: Int): PendingIntent? =
        PendingIntent.getBroadcast(context, 0, intent(context, id, time), flags or PendingIntent.FLAG_IMMUTABLE)

    /** Makes the waiting alarms match the plan: takes back what's gone and sets what's new. */
    @Synchronized
    fun schedule(context: Context, now: Instant = Instant.now()) {
        if (AppModel.isDemo) return
        val prefs = PhonePrefs.of(context)
        val alarms = context.getSystemService(AlarmManager::class.java)
        val data = AppModel.data
        val plan = if (allowed(context)) ReminderPlanner.everything(data, now) else emptyList()

        val wanted = LinkedHashMap<String, PlannedNotification?>()
        for (item in plan) wanted["${item.date.toEpochMilli()} ${item.id}"] = item
        wanted["${nextRefresh(now).toEpochMilli()} $refreshId"] = null

        val before = prefs.scheduled
        for (old in before - wanted.keys) {
            val id = old.substringAfter(' ')
            if (wanted.keys.any { it.substringAfter(' ') == id }) continue   // same reminder, new time: replaced below
            pending(context, id, 0, PendingIntent.FLAG_NO_CREATE)?.let { alarms.cancel(it); it.cancel() }
        }
        for ((key, item) in wanted) {
            if (setThisRun && key in before) continue
            val time = key.substringBefore(' ').toLong()
            val intent = pending(context, key.substringAfter(' '), time, PendingIntent.FLAG_UPDATE_CURRENT)!!
            when {
                item == null -> alarms.setAndAllowWhileIdle(AlarmManager.RTC, time, intent)
                !exactAllowed(context) -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, intent)
                // The clock-alarm kind is the one battery saving never holds back.
                item.alarm -> alarms.setAlarmClock(AlarmManager.AlarmClockInfo(time, open(context, item.kind)), intent)
                else -> alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, intent)
            }
        }
        prefs.scheduled = wanted.keys.toSet()
        setThisRun = true
        clearMarked(context)
    }

    /** Midnight, or the next dose today, whichever is first: when the widgets have something new to say. */
    private fun nextRefresh(now: Instant): Instant {
        val zone = ZoneId.systemDefault()
        val today = DayKey.key(now, zone)
        val midnight = DayKey.start(DayKey.adding(1, today), zone)!!.plusSeconds(2)
        val dose = AppModel.data.medicines.doses(today, now, zone).firstOrNull { it.due > now }?.due?.plusSeconds(2)
        return if (dose != null && dose < midnight) dose else midnight
    }

    // MARK: Showing

    /**
     * An alarm went off. The texts are worked out again now, so they carry the latest
     * numbers, and a goal that has been met in the meantime stays quiet.
     */
    suspend fun due(context: Context, id: String, time: Long) {
        AppModel.noticeDay()
        val at = if (time > 0) Instant.ofEpochMilli(time) else Instant.now()
        if (id != refreshId && Duration.between(at, Instant.now()) < Duration.ofHours(3)) {
            // Newest steps first, but the reminder never waits long for them.
            if (AppModel.data.reminders.any { it.kind == ReminderKind.stepsBehind && id.startsWith(it.id) }) {
                withTimeoutOrNull(6_000) { Steps.refresh(context, days = 2) }
            }
            ReminderPlanner.everything(AppModel.data, at.minusSeconds(1)).firstOrNull { it.id == id }?.let { show(context, it) }
        }
        schedule(context)
        Widgets.update(context)
    }

    fun show(context: Context, item: PlannedNotification) {
        if (!allowed(context)) return
        val private = item.kind == ReminderKind.medicine && !AppModel.data.settings.widgetMedicineNames ||
            item.kind == ReminderKind.period
        val channel = when {
            item.alarm -> channelAlarms
            item.kind == ReminderKind.medicine -> channelMedicine
            else -> channelReminders
        }
        val builder = NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(context.getColor(R.color.brand))
            .setContentTitle(item.title).setContentText(item.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(item.body))
            .setContentIntent(open(context, item.kind))
            .setAutoCancel(true)
            .setCategory(if (item.alarm) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(if (private) NotificationCompat.VISIBILITY_PRIVATE else NotificationCompat.VISIBILITY_PUBLIC)
        if (private) {
            // What a locked screen shows: no medicine name and nothing about the cycle.
            val medicine = item.kind == ReminderKind.medicine
            builder.setPublicVersion(NotificationCompat.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_notification).setColor(context.getColor(R.color.brand))
                .setContentTitle(if (medicine) "Medicine" else "Cycle")
                .setContentText(if (medicine) item.body else null).build())
        }
        if (DoseRef.of(item.id) != null) {
            builder.addAction(0, "Taken", PendingIntent.getBroadcast(context, 0,
                intent(context, item.id).setAction(ReminderReceiver.taken), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        }
        val notification = if (item.alarm) {
            val screen = Intent(context, AlarmActivity::class.java).setData(Uri.fromParts("tinystride", item.id, null))
                .putExtra("title", item.title).putExtra("body", item.body).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            builder.setFullScreenIntent(PendingIntent.getActivity(context, 0, screen,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE), true)
                .addAction(0, "Done", PendingIntent.getBroadcast(context, 0,
                    intent(context, item.id).setAction(ReminderReceiver.stop), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                .setOngoing(true).setTimeoutAfter(Duration.ofMinutes(5).toMillis())
                .build().apply { flags = flags or android.app.Notification.FLAG_INSISTENT }
        } else builder.build()
        try {
            NotificationManagerCompat.from(context).notify(tag(item.id), 1, notification)
        } catch (e: SecurityException) {
            // Notifications were turned off a moment ago.
        }
    }

    /** A dose's follow-up takes the place of its first notification. */
    private fun tag(id: String) = id.removeSuffix("-follow")

    fun dismiss(context: Context, id: String) = NotificationManagerCompat.from(context).cancel(tag(id), 1)

    /** Dose notifications still showing for doses that have been marked since. */
    private fun clearMarked(context: Context) {
        val medicines = AppModel.data.medicines
        for (shown in context.getSystemService(NotificationManager::class.java).activeNotifications) {
            val dose = shown.tag?.let { DoseRef.of(it) } ?: continue
            if (medicines.medicine(dose.medicineID) == null || medicines.log(dose.medicineID, dose.day, dose.slot) != null) {
                dismiss(context, shown.tag)
            }
        }
    }

    /** Opens the app where the reminder points. */
    private fun open(context: Context, kind: ReminderKind): PendingIntent {
        val page = when (kind) {
            ReminderKind.medicine -> "medicines"
            ReminderKind.period -> "cycle"
            ReminderKind.weeklyReview -> "lookback"
            else -> "today"
        }
        return PendingIntent.getActivity(context, 0, MainActivity.open(context, page),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** The Taken button on a dose notification. */
    fun taken(context: Context, id: String) {
        val dose = DoseRef.of(id) ?: return
        AppModel.change { medicines.mark(dose.medicineID, dose.day, dose.slot, DoseMark.taken) }
        dismiss(context, id)
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.data?.schemeSpecificPart ?: return
        when (intent.action) {
            due -> later { Reminders.due(context, id, intent.getLongExtra("time", 0)) }
            taken -> later {
                Reminders.taken(context, id)
                Reminders.schedule(context)
            }
            stop -> Reminders.dismiss(context, id)
        }
    }

    companion object {
        const val due = "app.tinystride.DUE"
        const val taken = "app.tinystride.TAKEN"
        const val stop = "app.tinystride.STOP"
    }
}

/** Runs [work] off the main thread and saves before the system may end the process. */
private fun BroadcastReceiver.later(work: suspend () -> Unit) {
    val result = goAsync()
    AppModel.scope.launch {
        try {
            withTimeoutOrNull(9_000) { work() }
            AppModel.flush()
        } finally {
            result.finish()
        }
    }
}

/** After a restart, an update or a clock change every alarm has to be set again. */
class RestartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AppModel.noticeDay()
        PhonePrefs.of(context).scheduled = emptySet()
        later {
            Steps.refresh(context, days = 2)
            Reminders.schedule(context)
            Widgets.update(context)
        }
    }
}
