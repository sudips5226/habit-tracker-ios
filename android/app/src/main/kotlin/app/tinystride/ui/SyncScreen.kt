package app.tinystride.ui

import android.text.format.DateUtils
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.automirrored.outlined.Logout
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.tinystride.core.SyncKeeper
import app.tinystride.core.SyncLock
import app.tinystride.phone.Syncing

/** Signing in to keep an iPhone and an Android phone the same. Entirely optional. */
class SyncPage : Page() {
    private enum class Ask { delete, off }
    private var asking by mutableStateOf<Ask?>(null)

    @Composable override fun Show() {
        val s = Syncing.status
        PageScreen("Sync") {
            s.note?.let {
                Section {
                    BlockCell { Text(it, color = palette.text, style = Type.sub) }
                    if (s.stopped) ActionRow("OK") { Syncing.dismiss() }
                }
            }
            if (s.name == null) SignedOut() else SignedIn(s)
        }
        when (asking) {
            Ask.delete -> Confirm("Delete the account?", "This removes the account and its synced copy from the server for good, and your other phone stops syncing. " +
                "Everything stays on both phones.", "Delete account", { Syncing.deleteAccount() }, { asking = null })
            Ask.off -> Confirm("Stop syncing medicines and Cycle?", "The locked copy is removed from the server and your other phone stops syncing them too. Each phone keeps what it has.",
                "Stop syncing them", { Syncing.turnOffPrivate() }, { asking = null })
            null -> {}
        }
    }

    @Composable private fun SignedOut() {
        val context = LocalContext.current
        Section("Your iPhone and Android phone", "Your habits, ticks, water and goals stay the same on both. Use the same Google account on each phone. " +
            "Steps, exercise minutes and sleep stay on the phone that counted them.") {
            ActionRow("Continue with Google", Icons.AutoMirrored.Outlined.Login, enabled = !Syncing.busy) { Syncing.signIn(context) }
        }
        Note("You don't need this to use the app. If you sign in, the app keeps your email address and a copy of what you sync on its server in India. " +
            "Medicines and Cycle are left out unless you turn them on, and are then locked so only your own phones can read them. You can delete all of it here at any time.")
    }

    @Composable private fun SignedIn(s: SyncKeeper.Status) {
        Section("Account", "Syncs when you open the app and after each change. Without internet everything works as usual and syncs later.") {
            InfoRow("Signed in", s.name!!)
            InfoRow("Last synced", s.lastSync?.let { if (System.currentTimeMillis() - it.toEpochMilli() < 60_000) "Just now" else DateUtils.getRelativeTimeSpanString(it.toEpochMilli(), System.currentTimeMillis().coerceAtLeast(it.toEpochMilli()), DateUtils.MINUTE_IN_MILLIS).toString() } ?: "Not yet")
            Cell({ Syncing.syncNow() }, !Syncing.busy) {
                RowIcon(Icons.Outlined.Sync)
                RowText("Sync now", palette.accent)
                if (Syncing.busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.5.dp)
            }
        }
        Section("Medicines and Cycle", "Off until you turn it on. They're locked on this phone before they're sent, with a code that only your phones have, so nobody else can read them, not even the app's maker. Your other phone asks for the code once.") {
            ToggleRow("Sync medicines and Cycle", s.includePrivate, Icons.Outlined.Lock, enabled = !Syncing.busy) { on ->
                if (!on) asking = Ask.off
                else Syncing.turnOnPrivate { if (it == SyncKeeper.Private.on) Nav.open(SyncCodePage()) else Nav.open(TypeCodePage()) }
            }
            if (s.includePrivate) LinkRow("Show the code", Icons.Outlined.Key) { Nav.open(SyncCodePage()) }
        }
        Section(footer = "Signing out stops syncing on this phone. Everything on this phone stays, also if you delete the account.") {
            ActionRow("Sign out", Icons.AutoMirrored.Outlined.Logout, enabled = !Syncing.busy) { Syncing.signOut() }
            ActionRow("Delete account", Icons.Outlined.DeleteOutline, palette.red, !Syncing.busy) { asking = Ask.delete }
        }
    }
}

/** The code that opens medicines and Cycle on the other phone. */
class SyncCodePage : Page() {
    @Composable override fun Show() = PageScreen("Your code") {
        val code = Syncing.status.code
        if (code == null) Empty("No code", "Medicines and Cycle aren't syncing.")
        else {
            Section(footer = "On your other phone, open Settings, Sync, turn on medicines and Cycle, and type this code. You only do it once.") {
                BlockCell {
                    val lines = SyncLock.pretty(code).split(" ").chunked(2)
                    for (l in lines) Text(l.joinToString("  "), Modifier.semantics { contentDescription = l.joinToString(" ").toList().joinToString(" ") },
                        palette.text, style = Type.title.copy(fontFamily = FontFamily.Monospace, fontWeight = FontWeight.SemiBold))
                }
            }
            Note("Keep it to yourself: with your account it opens your medicines and Cycle. It has no O, I, L or U, so a round letter is always a zero. " +
                "It stays here for as long as they sync. If you lose both phones and the code, the synced copy of them can't be opened again.")
        }
    }
}

/** Asked for once on the second phone. */
class TypeCodePage : Page() {
    private var text by mutableStateOf("")
    private var wrong by mutableStateOf(false)
    private var starting by mutableStateOf(false)

    @Composable override fun Show() {
        PageScreen("Type the code", save = "Done", canSave = text.count { it.isLetterOrDigit() } == 20 && !Syncing.busy, onSave = {
            Syncing.turnOnPrivate(text) {
                if (it == SyncKeeper.Private.on) Nav.close(this) else wrong = true
            }
        }) {
            Section("The code from your other phone", "There, open Settings, Sync, Show the code. Spaces and small letters don't matter.") {
                FieldRow(text, "20 letters and numbers", code = true) { text = it; wrong = false }
            }
            if (wrong) Note("That code doesn't open them. Check it on your other phone and try again.", palette.red)
            Syncing.status.note?.let { Note(it, palette.red) }
            Section { ActionRow("I don't have the code", Icons.Outlined.Key, enabled = !Syncing.busy) { starting = true } }
        }
        if (starting) Confirm("Start again with a new code?", "The locked copy is removed from the server and this phone makes a new one with its own medicines and Cycle. " +
            "Your other phone keeps what it has, stops syncing them, and asks for the new code when you turn them on there.", "Start again", {
            Syncing.startPrivateOver()
            Nav.close(this)
        }, { starting = false })
    }
}
