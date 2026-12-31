package app.tinystride.phone

import android.content.Context
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import app.tinystride.AppModel
import app.tinystride.core.DayKey
import app.tinystride.core.Interval
import app.tinystride.core.SleepMath
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import kotlin.reflect.KClass

/**
 * Android's shared health store: what a watch, a fitness app or the phone itself recorded.
 * This app only reads from it, and only steps, exercise and sleep.
 */
object HealthConnect {
    class Readings(
        val steps: Map<String, Double> = emptyMap(),
        /** Minutes of exercise by day; a day is here only when there was a session. */
        val exercise: Map<String, Double> = emptyMap(),
        val sleep: Map<String, Double> = emptyMap(),
    )

    val main = setOf(HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(ExerciseSessionRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class))
    val asked = main + HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND

    fun available(context: Context) = HealthConnectClient.getSdkStatus(context) == HealthConnectClient.SDK_AVAILABLE

    suspend fun granted(context: Context): Set<String> = try {
        HealthConnectClient.getOrCreate(context).permissionController.getGrantedPermissions()
    } catch (e: Exception) { emptySet() }

    suspend fun read(context: Context, days: Int): Readings {
        if (!available(context)) return Readings()
        val client = HealthConnectClient.getOrCreate(context)
        val granted = granted(context)
        val first = DayKey.date(DayKey.adding(1 - days, AppModel.today)) ?: return Readings()
        val from = DayKey.start(DayKey.key(first)) ?: return Readings()
        fun may(kind: KClass<out Record>) = HealthPermission.getReadPermission(kind) in granted

        val steps = quietly {
            if (!may(StepsRecord::class)) emptyMap() else client.aggregateGroupByPeriod(AggregateGroupByPeriodRequest(
                setOf(StepsRecord.COUNT_TOTAL), TimeRangeFilter.between(first.atStartOfDay(), LocalDateTime.now()), Period.ofDays(1)))
                .associate { DayKey.key(it.startTime.toLocalDate()) to (it.result[StepsRecord.COUNT_TOTAL] ?: 0L).toDouble() }
        }
        val exercise = quietly {
            if (!may(ExerciseSessionRecord::class)) emptyMap()
            else client.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(from, Instant.now()))).records
                .groupBy { DayKey.key(it.startTime) }
                .mapValues { (_, list) -> SleepMath.mergedSeconds(list.map { Interval(it.startTime, it.endTime) }) / 60 }
        }
        val sleep = quietly {
            if (!may(SleepSessionRecord::class)) emptyMap()
            else SleepMath.hoursByDay(client.readRecords(ReadRecordsRequest(SleepSessionRecord::class,
                TimeRangeFilter.between(from.minus(Duration.ofHours(12)), Instant.now()))).records.flatMap(::asleep))
                .filterKeys { it >= DayKey.key(first) }
        }
        return Readings(steps, exercise, sleep)
    }

    private val awake = setOf(SleepSessionRecord.STAGE_TYPE_AWAKE, SleepSessionRecord.STAGE_TYPE_OUT_OF_BED,
        SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED)

    private fun asleep(night: SleepSessionRecord): List<Interval> =
        if (night.stages.isEmpty()) listOf(Interval(night.startTime, night.endTime))
        else night.stages.filter { it.stage !in awake }.map { Interval(it.startTime, it.endTime) }

    /** Health Connect refuses reads in the background without its own permission; the saved values stay then. */
    private suspend fun quietly(read: suspend () -> Map<String, Double>): Map<String, Double> = try {
        read()
    } catch (e: Exception) {
        if (e is kotlinx.coroutines.CancellationException) throw e
        Log.w("HealthConnect", "Couldn't read", e)
        emptyMap()
    }
}
