package `in`.rexonspace.rexon_home

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import java.util.concurrent.Executors

class SyncAlarmReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent?) {
    val appCtx = context.applicationContext
    val pendingResult = goAsync()
    val wl =
        try {
          (appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager)
              ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RexonHome::SyncAlarmLock")
              ?.apply {
                setReferenceCounted(false)
                acquire(20_000L)
              }
        } catch (_: Exception) {
          null
        }
    executor.execute {
      try {
        HomeBackgroundSync.runSyncNow(appCtx)
      } finally {
        try {
          if (wl?.isHeld == true) wl.release()
        } catch (_: Exception) {}
        pendingResult.finish()
      }
    }
  }

  companion object {
    private val executor = Executors.newSingleThreadExecutor()
  }
}

