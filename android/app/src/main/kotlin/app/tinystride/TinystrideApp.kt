package app.tinystride

import android.app.Application
import app.tinystride.phone.Files
import app.tinystride.phone.Refresh
import app.tinystride.phone.Reminders
import app.tinystride.phone.Syncing

class TinystrideApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppModel.start(this)
        Syncing.start(this)
        Reminders.makeChannels(this)
        Files.clearOld(this)
        Refresh.keepGoing(this)
        AppModel.rescheduleSoon()
    }
}
