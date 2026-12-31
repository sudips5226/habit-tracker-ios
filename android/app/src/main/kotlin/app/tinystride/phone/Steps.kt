package app.tinystride.phone

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import android.util.Log
import app.tinystride.AppModel
import app.tinystride.core.DayKey
import app.tinystride.core.HabitKind
import app.tinystride.core.HabitSource
import app.tinystride.core.habit
import app.tinystride.core.higherOf
import app.tinystride.core.rounded
import app.tinystride.core.setSnapshot
import app.tinystride.core.typeByHand
import app.tinystride.core.updateHabit
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.fitness.FitnessLocal
import com.google.android.gms.fitness.LocalRecordingClient
import com.google.android.gms.fitness.data.LocalDataType
import com.google.android.gms.fitness.data.LocalField
import com.google.android.gms.fitness.request.LocalDataReadRequest
import com.google.android.gms.tasks.Task
import java.time.Duration
import java.time.Instant
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Fills steps, exercise and sleep from the phone. Steps can come from two places, and the
 * higher count for a day wins:
 *  - this phone's step counter, kept running by Google Play services even when the app is
 *    closed (no account, nothing sent), with the bare sensor as a second way
 *  - Health Connect, which also has what a watch or another fitness app counted
 */
object Steps {
    private const val tag = "Steps"
    private val one = Mutex()

    fun canCount(context: Context): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_STEP_COUNTER)

    fun allowed(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED

    /** Starts counting with this phone. */
    suspend fun start(context: Context) {
        PhonePrefs.of(context).countSteps = true
        subscribe(context)
        settle(context)
        refresh(context)
    }

    fun stop(context: Context) {
        PhonePrefs.of(context).countSteps = false
        if (playServices(context)) FitnessLocal.getLocalRecordingClient(context).unsubscribe(LocalDataType.TYPE_STEP_COUNT_DELTA)
        settle(context)
    }

    suspend fun useHealthConnect(context: Context) {
        PhonePrefs.of(context).healthConnect = true
        settle(context)
        refresh(context)
    }

    fun leaveHealthConnect(context: Context) {
        PhonePrefs.of(context).healthConnect = false
        settle(context)
    }

    /**
     * Makes each habit follow the two switches: filled in by the phone where something can
     * fill it in, typed by hand where nothing can. Exercise and sleep need Health Connect.
     */
    fun settle(context: Context) {
        val prefs = PhonePrefs.of(context)
        AppModel.change {
            settings = settings.copy(healthAsked = true)
            for (kind in AppModel.healthKinds) {
                if (prefs.healthConnect || prefs.countSteps && kind == HabitKind.steps) {
                    habit(kind)?.let { h -> updateHabit(h.id) { it.copy(source = HabitSource.health) } }
                } else {
                    typeByHand(kind)
                }
            }
        }
    }

    /** Reads the last [days] days and saves what changed. */
    suspend fun refresh(context: Context, days: Int = 35) {
        if (AppModel.isDemo || !AppModel.usesHealth) return
        one.withLock {
            val prefs = PhonePrefs.of(context)
            // Asking again does nothing while it's counting, and starts it again if Play services dropped it.
            if (prefs.countSteps) subscribe(context)
            val phone = if (prefs.countSteps && allowed(context)) higherOf(fromPlayServices(context, days), fromSensor(context)) else emptyMap()
            val health = if (prefs.healthConnect) HealthConnect.read(context, days) else HealthConnect.Readings()
            save(higherOf(phone, health.steps), health, prefs.countSteps || prefs.healthConnect)
        }
    }

    private fun save(steps: Map<String, Double>, health: HealthConnect.Readings, reading: Boolean) {
        val data = AppModel.data
        val index = AppModel.index
        val today = AppModel.today
        val now = Instant.now()
        val changes = mutableListOf<app.tinystride.core.AppData.() -> Unit>()

        data.habit(HabitKind.steps)?.takeIf { it.source == HabitSource.health && reading }?.let { h ->
            for (day in steps.keys + today) {
                val old = index.snapshot(h.id, day)
                // A higher count that came with an iPhone backup, or from earlier today, stays.
                val value = maxOf(steps[day] ?: 0.0, old?.total ?: 0.0)
                val stale = day == today && old != null && Duration.between(old.updated, now) > Duration.ofMinutes(15)
                if (old == null && (value > 0 || day == today) || old != null && value > old.total || stale) {
                    changes += { setSnapshot(h.id, day, value, at = now) }
                }
            }
        }
        data.habit(HabitKind.exercise)?.takeIf { it.source == HabitSource.health }?.let { h ->
            for ((day, minutes) in health.exercise) {
                val old = index.snapshot(h.id, day)
                val value = minutes.rounded()
                if (old == null || old.total != value || !old.workout) changes += { setSnapshot(h.id, day, value, workout = true, at = now) }
            }
        }
        data.habit(HabitKind.sleep)?.takeIf { it.source == HabitSource.health }?.let { h ->
            for ((day, hours) in health.sleep) {
                val value = (hours * 10).rounded() / 10
                if (index.snapshot(h.id, day)?.total != value) changes += { setSnapshot(h.id, day, value, at = now) }
            }
        }
        if (changes.isNotEmpty()) AppModel.change { changes.forEach { it() } }
    }

    // MARK: Google Play services' step counter

    private fun playServices(context: Context) = GoogleApiAvailability.getInstance()
        .isGooglePlayServicesAvailable(context, LocalRecordingClient.LOCAL_RECORDING_CLIENT_MIN_VERSION_CODE) == ConnectionResult.SUCCESS

    private suspend fun subscribe(context: Context) {
        if (!allowed(context) || !playServices(context)) return
        try {
            withTimeoutOrNull(5_000) {
                FitnessLocal.getLocalRecordingClient(context).subscribe(LocalDataType.TYPE_STEP_COUNT_DELTA).wait()
            }
        } catch (e: Exception) {
            Log.w(tag, "Play services can't count steps here", e)
        }
    }

    /** It keeps 10 days. */
    private suspend fun fromPlayServices(context: Context, days: Int): Map<String, Double> {
        if (!playServices(context)) return emptyMap()
        val first = DayKey.adding(1 - minOf(days, 10), AppModel.today)
        val start = DayKey.start(first) ?: return emptyMap()
        val request = LocalDataReadRequest.Builder()
            .aggregate(LocalDataType.TYPE_STEP_COUNT_DELTA)
            .bucketByTime(1, TimeUnit.DAYS)
            .setTimeRange(start.epochSecond, Instant.now().epochSecond, TimeUnit.SECONDS)
            .build()
        return try {
            val answer = withTimeoutOrNull(5_000) { FitnessLocal.getLocalRecordingClient(context).readData(request).wait() }
            answer?.buckets.orEmpty().associate { bucket ->
                val steps = bucket.dataSets.flatMap { it.dataPoints }.sumOf { it.getValue(LocalField.FIELD_STEPS).asInt() }
                DayKey.key(Instant.ofEpochSecond(bucket.getStartTime(TimeUnit.SECONDS))) to steps.toDouble()
            }.filterValues { it > 0 }
        } catch (e: Exception) {
            // Not subscribed yet, for example after an update of Play services: ask again for next time.
            Log.w(tag, "Couldn't read Play services' steps", e)
            subscribe(context)
            emptyMap()
        }
    }

    // MARK: The bare sensor

    private suspend fun fromSensor(context: Context): Map<String, Double> {
        val prefs = PhonePrefs.of(context)
        val count = withTimeoutOrNull(2_000) { sensorCount(context) } ?: return prefs.tally.days
        val switchedOn = Instant.now().minusMillis(SystemClock.elapsedRealtime())
        val tally = prefs.tally.reading(count, Instant.now(), switchedOn)
        prefs.tally = tally
        return tally.days
    }

    private suspend fun sensorCount(context: Context): Long? = suspendCancellableCoroutine { done ->
        val manager = context.getSystemService(SensorManager::class.java)
        val sensor = manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                manager.unregisterListener(this)
                if (done.isActive) done.resume(event.values[0].toLong())
            }
            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
        }
        if (sensor == null || !manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)) {
            done.resume(null)
        } else {
            done.invokeOnCancellation { manager.unregisterListener(listener) }
        }
    }
}

/** Waits for a Google Play services answer. */
suspend fun <T> Task<T>.wait(): T = suspendCancellableCoroutine { done ->
    addOnSuccessListener { if (done.isActive) done.resume(it) }
    addOnFailureListener { if (done.isActive) done.resumeWithException(it) }
}
