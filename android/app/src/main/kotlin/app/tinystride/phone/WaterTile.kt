package app.tinystride.phone

import android.content.ComponentName
import android.content.Context
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import app.tinystride.AppModel
import app.tinystride.core.Glance
import app.tinystride.core.LogSource

/** "Log water" among the quick settings that you pull down from the top: one tap adds a glass. */
class WaterTile : TileService() {
    override fun onStartListening() = show()

    override fun onClick() {
        AppModel.noticeDay()
        if (glance().water == null) return
        AppModel.addWater(LogSource.control)
        AppModel.flush()
        show()
    }

    private fun glance() = Glance.of(AppModel.data, AppModel.today)

    private fun show() {
        AppModel.noticeDay()
        val tile = qsTile ?: return
        val water = glance().water
        tile.state = if (water == null) Tile.STATE_UNAVAILABLE else if (water.done) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.subtitle = water?.text ?: "Water is off"
        tile.updateTile()
    }

    companion object {
        fun refresh(context: Context) = requestListeningState(context, ComponentName(context, WaterTile::class.java))
    }
}
