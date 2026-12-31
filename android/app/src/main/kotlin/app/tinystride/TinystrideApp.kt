package app.tinystride

import android.app.Application
import app.tinystride.phone.Files
import app.tinystride.phone.Refresh
import app.tinystride.phone.Reminders

class TinystrideApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppModel.start(this)
        Reminders.makeChannels(this)
        Files.clearOld(this)
        Refresh.keepGoing(this)
        AppModel.rescheduleSoon()
    }
}
