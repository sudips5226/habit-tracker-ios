package app.tinystride.phone

import android.content.Context
import androidx.core.content.edit
import app.tinystride.core.Codec
import app.tinystride.core.StepTally

/** Choices and readings that belong to this phone and never go into a backup file. */
class PhonePrefs private constructor(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("phone", Context.MODE_PRIVATE)

    /** Count steps with this phone's own step counter. */
    var countSteps: Boolean
        get() = prefs.getBoolean("countSteps", false)
        set(on) = prefs.edit { putBoolean("countSteps", on) }

    /** Read steps, exercise and sleep from Health Connect. */
    var healthConnect: Boolean
        get() = prefs.getBoolean("healthConnect", false)
        set(on) = prefs.edit { putBoolean("healthConnect", on) }

    var tally: StepTally
        get() = prefs.getString("tally", null)?.let {
            try { Codec.json.decodeFromString(StepTally.serializer(), it) } catch (e: IllegalArgumentException) { null }
        } ?: StepTally()
        set(value) = prefs.edit { putString("tally", Codec.json.encodeToString(StepTally.serializer(), value)) }

    /** The reminders handed to Android's alarm clock, as "time id", so they can be taken back. */
    var scheduled: Set<String>
        get() = prefs.getStringSet("scheduled", null)?.toSet() ?: emptySet()
        set(value) = prefs.edit { putStringSet("scheduled", value) }

    companion object {
        @Volatile private var shared: PhonePrefs? = null
        fun of(context: Context): PhonePrefs = shared ?: PhonePrefs(context).also { shared = it }
    }
}
