package `in`.rexonspace.rexon_home

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.concurrent.Executors

class SyncAlarmReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent?) {
    val pendingResult = goAsync()
    executor.execute {
      try {
        HomeBackgroundSync.runSyncNow(context.applicationContext)
      } finally {
        pendingResult.finish()
      }
    }
  }

  companion object {
    private val executor = Executors.newSingleThreadExecutor()
  }
}

