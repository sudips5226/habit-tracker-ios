package app.tinystride.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.tinystride.AppModel

enum class Tab { today, insights, medicines, cycle, reminders }

/** A screen opened over the tabs. It holds what's typed on it, so nothing is lost while another page is on top. */
abstract class Page {
    val key = next()
    @Composable abstract fun Show()

    companion object {
        private var last by mutableIntStateOf(0)
        private fun next(): Int { last += 1; return last }
    }
}

/** Which tab is showing and which pages are on top of it. */
object Nav {
    var tab by mutableStateOf(Tab.today)
    val pages = mutableStateListOf<Page>()

    /** A plain message with an OK button. */
    class Message(val title: String, val text: String)
    var message by mutableStateOf<Message?>(null)

    fun open(page: Page) { pages.add(page) }
    fun back() { pages.removeLastOrNull() }

    /** Closes [page] and whatever is above it. */
    fun close(page: Page) {
        val i = pages.indexOf(page)
        if (i >= 0) while (pages.size > i) pages.removeAt(pages.size - 1)
    }

    /** From a notification or a widget. */
    fun go(place: String) {
        pages.clear()
        when (place) {
            "medicines" -> tab = if (AppModel.showsMedicines) Tab.medicines else Tab.today
            "cycle" -> tab = if (AppModel.cycle.enabled) Tab.cycle else Tab.today
            "lookback" -> { tab = Tab.insights; open(LookBackPage()) }
            "today" -> tab = Tab.today
        }
    }
}
