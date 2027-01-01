package `in`.rexonspace.rexon_home

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class TransferForegroundService : Service() {
  private var wakeLock: PowerManager.WakeLock? = null
  private var wifiLock: WifiManager.WifiLock? = null

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    ensureChannels(applicationContext)

    val action = intent?.action ?: ACTION_UPDATE
    if (action == ACTION_STOP) {
      stopSelfAndClear()
      return START_NOT_STICKY
    }

    activeInstance = this
    val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Transferring files"
    val body = intent?.getStringExtra(EXTRA_BODY) ?: "In progress..."
    val progress = intent?.getIntExtra(EXTRA_PROGRESS, 0) ?: 0
    val indeterminate = intent?.getBooleanExtra(EXTRA_INDETERMINATE, false) ?: false

    acquireLocks()
    isRunning = true

    val notif = buildProgressNotification(applicationContext, title, body, progress, indeterminate)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      startForeground(
          NOTIF_PROGRESS_ID,
          notif,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
      )
    } else {
      startForeground(NOTIF_PROGRESS_ID, notif)
    }

    return START_NOT_STICKY
  }

  private fun stopSelfAndClear() {
    isRunning = false
    if (activeInstance === this) {
      activeInstance = null
    }
    releaseLocks()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
      stopForeground(STOP_FOREGROUND_REMOVE)
    } else {
      @Suppress("DEPRECATION")
      stopForeground(true)
    }
    stopSelf()
  }

  override fun onDestroy() {
    isRunning = false
    if (activeInstance === this) {
      activeInstance = null
    }
    releaseLocks()
    super.onDestroy()
  }

  private fun acquireLocks() {
    try {
      if (wakeLock == null) {
        val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock =
            pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RexonHome::TransferWakeLock").apply {
              setReferenceCounted(false)
            }
      }
      if (wakeLock?.isHeld == false) {
        wakeLock?.acquire(30L * 60L * 1000L)
      }
    } catch (_: Exception) {}

    try {
      if (wifiLock == null) {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val mode =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
              WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
              @Suppress("DEPRECATION")
              WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
        wifiLock =
            wm.createWifiLock(mode, "RexonHome::TransferWifiLock").apply {
              setReferenceCounted(false)
            }
      }
      if (wifiLock?.isHeld == false) {
        wifiLock?.acquire()
      }
    } catch (_: Exception) {}
  }

  private fun releaseLocks() {
    try {
      if (wakeLock?.isHeld == true) wakeLock?.release()
    } catch (_: Exception) {}
    try {
      if (wifiLock?.isHeld == true) wifiLock?.release()
    } catch (_: Exception) {}
  }

  companion object {
    const val ACTION_UPDATE = "in.rexonspace.rexon_home.TRANSFER_UPDATE"
    const val ACTION_STOP = "in.rexonspace.rexon_home.TRANSFER_STOP"

    const val EXTRA_TITLE = "title"
    const val EXTRA_BODY = "body"
    const val EXTRA_PROGRESS = "progress"
    const val EXTRA_INDETERMINATE = "indeterminate"

    private const val CHANNEL_PROGRESS = "rexon_transfers"
    private const val CHANNEL_RESULT = "rexon_transfer_done"
    private const val NOTIF_PROGRESS_ID = 2001

    @Volatile private var isRunning = false
    @Volatile private var activeInstance: TransferForegroundService? = null

    fun update(
        context: Context,
        title: String,
        body: String,
        progress: Int,
        indeterminate: Boolean,
    ) {
      ensureChannels(context)
      val intent =
          Intent(context, TransferForegroundService::class.java).apply {
            action = ACTION_UPDATE
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
            putExtra(EXTRA_PROGRESS, progress.coerceIn(0, 100))
            putExtra(EXTRA_INDETERMINATE, indeterminate)
          }
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          context.startForegroundService(intent)
        } else {
          context.startService(intent)
        }
      } catch (_: Exception) {}
    }

    fun finish(
        context: Context,
        title: String?,
        body: String?,
        isError: Boolean,
    ) {
      ensureChannels(context)
      val instance = activeInstance
      if (instance != null) {
        instance.stopSelfAndClear()
      } else if (isRunning) {
        try {
          context.stopService(Intent(context, TransferForegroundService::class.java))
        } catch (_: Exception) {}
      }

      if (!title.isNullOrEmpty() && !body.isNullOrEmpty() && canPostNotifications(context)) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
              Notification.Builder(context, CHANNEL_RESULT)
            } else {
              @Suppress("DEPRECATION")
              Notification.Builder(context)
            }

        val pi = appLaunchPendingIntent(context, 2002 + (title.hashCode() and 0x3FF))
        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setWhen(System.currentTimeMillis())

        if (pi != null) builder.setContentIntent(pi)
        val notifId = if (isError) 2099 else (2003 + (title.hashCode() and 0x3F))
        nm.notify(notifId, builder.build())
      }
    }

    private fun buildProgressNotification(
        context: Context,
        title: String,
        body: String,
        progress: Int,
        indeterminate: Boolean,
    ): Notification {
      val builder =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_PROGRESS)
          } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
          }
      val pi = appLaunchPendingIntent(context, NOTIF_PROGRESS_ID)
      builder
          .setSmallIcon(R.mipmap.ic_launcher)
          .setContentTitle(title)
          .setContentText(body)
          .setOngoing(true)
          .setOnlyAlertOnce(true)
          .setProgress(100, progress.coerceIn(0, 100), indeterminate)
          .setWhen(System.currentTimeMillis())

      if (pi != null) builder.setContentIntent(pi)
      return builder.build()
    }

    private fun appLaunchPendingIntent(context: Context, reqCode: Int): PendingIntent? {
      val launch =
          context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
          } ?: return null
      return PendingIntent.getActivity(
          context,
          reqCode,
          launch,
          PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )
    }

    private fun canPostNotifications(context: Context): Boolean {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
      return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
          PackageManager.PERMISSION_GRANTED
    }

    private fun ensureChannels(context: Context) {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
      val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
      if (nm.getNotificationChannel(CHANNEL_PROGRESS) == null) {
        nm.createNotificationChannel(
            NotificationChannel(
                    CHANNEL_PROGRESS,
                    "Active Transfers & Uploads",
                    NotificationManager.IMPORTANCE_LOW,
                )
                .apply {
                  description = "Progress notifications for SFTP transfers and Cloud uploads"
                },
        )
      }
      if (nm.getNotificationChannel(CHANNEL_RESULT) == null) {
        nm.createNotificationChannel(
            NotificationChannel(
                    CHANNEL_RESULT,
                    "Transfer Alerts",
                    NotificationManager.IMPORTANCE_HIGH,
                )
                .apply { description = "Completed or failed SFTP and Cloud transfer alerts" },
        )
      }
    }
  }
}

