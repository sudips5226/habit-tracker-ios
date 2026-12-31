package app.tinystride.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bed
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.Laptop
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.Medication
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.PhoneDisabled
import androidx.compose.material.icons.filled.Psychology
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.SelfImprovement
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.ui.graphics.vector.ImageVector
import app.tinystride.core.Habit
import app.tinystride.core.HabitKind

/** The saved data names Apple's symbols. These are the Android pictures for the same things. */
object HabitIcons {
    /** Offered for a habit of your own, in the iPhone app's order. */
    val choices = listOf("star.fill", "book.fill", "pills.fill", "leaf.fill", "brain.head.profile", "figure.mind.and.body",
        "music.note", "pencil", "sun.max.fill", "hand.raised.fill", "phone.down.fill", "cup.and.saucer.fill",
        "dumbbell.fill", "bicycle", "heart.fill", "sparkles")

    fun of(symbol: String): ImageVector = when (symbol.removeSuffix(".fill")) {
        "book" -> Icons.AutoMirrored.Filled.MenuBook
        "pills" -> Icons.Filled.Medication
        "leaf" -> Icons.Filled.Eco
        "brain.head.profile" -> Icons.Filled.Psychology
        "figure.mind.and.body", "figure.flexibility", "figure.cooldown" -> Icons.Filled.SelfImprovement
        "music.note" -> Icons.Filled.MusicNote
        "pencil" -> Icons.Filled.Edit
        "sun.max" -> Icons.Filled.WbSunny
        "hand.raised" -> Icons.Filled.PanTool
        "phone.down" -> Icons.Filled.PhoneDisabled
        "cup.and.saucer" -> Icons.Filled.LocalCafe
        "dumbbell" -> Icons.Filled.FitnessCenter
        "bicycle" -> Icons.AutoMirrored.Filled.DirectionsBike
        "heart" -> Icons.Filled.Favorite
        "sparkles" -> Icons.Filled.AutoAwesome
        "figure.walk", "shoeprints" -> Icons.AutoMirrored.Filled.DirectionsWalk
        "figure.run" -> Icons.AutoMirrored.Filled.DirectionsRun
        "fork.knife" -> Icons.Filled.Restaurant
        "drop" -> Icons.Filled.WaterDrop
        "bed.double" -> Icons.Filled.Bed
        "moon" -> Icons.Filled.Bedtime
        "laptopcomputer" -> Icons.Filled.Laptop
        else -> Icons.Filled.Star
    }

    fun of(habit: Habit): ImageVector = when (habit.kind) {
        HabitKind.water -> Icons.Outlined.WaterDrop
        HabitKind.sleep -> Icons.Filled.Bedtime
        else -> of(habit.icon)
    }
}
