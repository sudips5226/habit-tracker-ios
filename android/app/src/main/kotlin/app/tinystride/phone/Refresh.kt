package app.tinystride.phone

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import app.tinystride.AppModel
import app.tinystride.widget.Widgets
import java.util.concurrent.TimeUnit

/** Every half hour or so: the newest steps, the reminders planned again and the widgets redrawn. */
class Refresh(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        AppModel.noticeDay()
        Syncing.now()
        Steps.refresh(applicationContext, days = 2)
        Syncing.finish()
        Reminders.schedule(applicationContext)
        Widgets.update(applicationContext)
        AppModel.flush()
        return Result.success()
    }

    companion object {
        fun keepGoing(context: Context) {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("refresh", ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<Refresh>(30, TimeUnit.MINUTES).build())
        }
    }
}
