package app.tinystride.phone

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.tinystride.ui.Brand
import app.tinystride.ui.TinystrideTheme
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.delay

/** What fills the screen while a reminder rings as an alarm. The sound belongs to its notification. */
class AlarmActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dark = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(dark, dark)
        val id = intent.data?.schemeSpecificPart ?: return finish()
        val title = intent.getStringExtra("title") ?: "Reminder"
        val body = intent.getStringExtra("body") ?: ""
        setContent {
            TinystrideTheme {
                LaunchedEffect(Unit) {
                    delay(5 * 60_000)
                    finish()
                }
                Column(Modifier.fillMaxSize().background(Brand.gradient).safeDrawingPadding().padding(28.dp),
                    verticalArrangement = Arrangement.SpaceBetween, horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(LocalTime.now().format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)), color = Color.White,
                        fontSize = 60.sp, fontWeight = FontWeight.Light, modifier = Modifier.padding(top = 60.dp))
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(title, color = Color.White, fontSize = 30.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                        Text(body, color = Color.White, fontSize = 18.sp, textAlign = TextAlign.Center)
                    }
                    Button({ Reminders.dismiss(this@AlarmActivity, id); finish() },
                        Modifier.fillMaxWidth().padding(bottom = 24.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Brand.indigo)) {
                        Text("Done", fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(vertical = 10.dp))
                    }
                }
            }
        }
    }
}
