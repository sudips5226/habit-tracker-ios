package app.tinystride.ui

import android.Manifest
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.lifecycleScope
import app.tinystride.AppModel
import app.tinystride.phone.HealthConnect
import app.tinystride.phone.PhonePrefs
import app.tinystride.phone.Reminders
import app.tinystride.phone.Steps
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Asking Android for a permission, only when the person turns on the thing that needs it. */
class Asker(private val activity: ComponentActivity) {
    private var answer: CompletableDeferred<Boolean>? = null
    private var healthAnswer: CompletableDeferred<Set<String>>? = null
    private val permission = activity.registerForActivityResult(RequestPermission()) { answer?.complete(it) }
    private val health = activity.registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { healthAnswer?.complete(it) }

    suspend fun ask(name: String): Boolean {
        val wait = CompletableDeferred<Boolean>().also { answer = it }
        permission.launch(name)
        return wait.await()
    }

    suspend fun askHealth(): Set<String> {
        val wait = CompletableDeferred<Set<String>>().also { healthAnswer = it }
        health.launch(HealthConnect.asked)
        return wait.await()
    }

    fun launch(work: suspend () -> Unit) { activity.lifecycleScope.launch { work() } }
    fun open(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: android.content.ActivityNotFoundException) { false }
}

object Asking {
    var host: Asker? = null

    // Kept as state so the screens follow a change made in Android's settings.
    var notificationsOff by mutableStateOf(false)
        private set
    var exactOff by mutableStateOf(false)
        private set
    var counting by mutableStateOf(false)
        private set
    var healthConnect by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var stepsNote by mutableStateOf<String?>(null)

    fun look(context: Context) {
        val prefs = PhonePrefs.of(context)
        notificationsOff = !Reminders.allowed(context)
        exactOff = !Reminders.exactAllowed(context)
        counting = prefs.countSteps && Steps.allowed(context)
        healthConnect = prefs.healthConnect
        if (prefs.countSteps && !Steps.allowed(context)) stepsNote = noAccess
    }

    private const val noAccess = "Android's \"Physical activity\" permission is off for Tinystride, so this phone can't count your steps. Turn it on under Permissions in the app's settings."

    fun notifications() {
        val host = host ?: return
        host.launch {
            notificationsOff = !host.ask(Manifest.permission.POST_NOTIFICATIONS)
            AppModel.rescheduleSoon()
        }
    }

    fun countSteps(context: Context, on: Boolean) {
        val host = host ?: return
        if (!on) {
            Steps.stop(context)
            stepsNote = null
            return look(context)
        }
        host.launch {
            busy = true
            stepsNote = null
            if (!Steps.canCount(context)) {
                stepsNote = "This phone has no step counter. You can use Health Connect, or type your steps in."
            } else if (host.ask(Manifest.permission.ACTIVITY_RECOGNITION)) {
                withContext(Dispatchers.Default) { Steps.start(context) }
            } else {
                stepsNote = noAccess
            }
            busy = false
            look(context)
        }
    }

    fun useHealthConnect(context: Context, on: Boolean) {
        val host = host ?: return
        if (!on) {
            Steps.leaveHealthConnect(context)
            stepsNote = null
            return look(context)
        }
        host.launch {
            busy = true
            stepsNote = null
            if (!HealthConnect.available(context)) {
                stepsNote = if (HealthConnectClient.getSdkStatus(context) == HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED)
                    "Health Connect has to be installed or updated from the Play Store first."
                else "This phone doesn't have Health Connect."
            } else if (host.askHealth().intersect(HealthConnect.main).isNotEmpty() || HealthConnect.granted(context).intersect(HealthConnect.main).isNotEmpty()) {
                withContext(Dispatchers.Default) { Steps.useHealthConnect(context) }
            } else {
                stepsNote = "Health Connect didn't allow it. You can change that in Android's settings, under Health Connect."
            }
            busy = false
            look(context)
        }
    }

    fun refreshSteps(context: Context) {
        host?.launch {
            busy = true
            withContext(Dispatchers.Default) { Steps.refresh(context) }
            busy = false
        }
    }

    // MARK: Android's own settings pages

    private fun app(context: Context) = Uri.fromParts("package", context.packageName, null)

    fun openNotificationSettings(context: Context) =
        host?.open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))

    fun openAlarmSettings(context: Context) = host?.open(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app(context)))

    fun openAppSettings(context: Context) = host?.open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app(context)))
}
