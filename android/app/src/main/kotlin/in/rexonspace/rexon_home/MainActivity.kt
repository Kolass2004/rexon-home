package `in`.rexonspace.rexon_home

import android.app.Activity
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.CookieManager
import android.webkit.WebStorage
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : AudioServiceFragmentActivity() {
  private val syncExecutor = Executors.newSingleThreadExecutor()
  private var pendingAuthResult: MethodChannel.Result? = null
  private val reqDeviceCredential = 4109
  private var shareChannel: MethodChannel? = null
  private var pendingSharePayload: Map<String, Any>? = null
  private var hermesNotifChannel: MethodChannel? = null
  private var pendingHermesSessionId: String? = null
  private var widgetsChannel: MethodChannel? = null
  private var pendingWidgetRoute: Map<String, Any>? = null
  private var mediaRecorder: MediaRecorder? = null
  private var recordingFilePath: String? = null
  private var recordingStartMs: Long = 0L
  private var mediaPlayer: MediaPlayer? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    applyHighRefreshRate()
    cleanupStaleShareCache()
    handleShareIntent(intent, fromNewIntent = false)
    handleHermesIntent(intent, fromNewIntent = false)
    handleWidgetRouteIntent(intent, fromNewIntent = false)
  }

  override fun onAttachedToWindow() {
    super.onAttachedToWindow()
    applyHighRefreshRate()
  }

  override fun onResume() {
    super.onResume()
    applyHighRefreshRate()
  }

  private fun applyHighRefreshRate() {
    try {
      val activeDisplay =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
          } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
          } ?: return

      val currentMode = activeDisplay.mode
      val sameRes =
          activeDisplay.supportedModes.filter {
            it.physicalWidth == currentMode.physicalWidth &&
                it.physicalHeight == currentMode.physicalHeight
          }
      val candidates = sameRes.ifEmpty { activeDisplay.supportedModes.toList() }
      val target120 =
          candidates
              .filter { it.refreshRate >= 119f && it.refreshRate <= 121f }
              .maxByOrNull { it.refreshRate }
      val bestMode = target120 ?: candidates.maxByOrNull { it.refreshRate } ?: return

      val attrs = window.attributes
      if (attrs.preferredDisplayModeId != bestMode.modeId) {
        attrs.preferredDisplayModeId = bestMode.modeId
        attrs.preferredRefreshRate = bestMode.refreshRate
        window.attributes = attrs
      }
    } catch (_: Exception) {}
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    handleShareIntent(intent, fromNewIntent = true)
    handleHermesIntent(intent, fromNewIntent = true)
    handleWidgetRouteIntent(intent, fromNewIntent = true)
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/gmail")
        .setMethodCallHandler { call, result ->
          if (call.method == "openMail") {
            val url = call.argument<String>("url")
            if (url.isNullOrEmpty()) {
              result.error("INVALID_URL", "URL is missing", null)
              return@setMethodCallHandler
            }
            try {
              val gmailIntent =
                  Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    setPackage("com.google.android.gm")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                  }
              startActivity(gmailIntent)
              result.success(true)
            } catch (_: ActivityNotFoundException) {
              try {
                val browserIntent =
                    Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                startActivity(browserIntent)
                result.success(true)
              } catch (e: Exception) {
                result.error("UNAVAILABLE", e.message, null)
              }
            }
          } else {
            result.notImplemented()
          }
        }

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/sync")
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "configureSync" -> {
              val email = call.argument<String>("email")
              val enabled = call.argument<Boolean>("enabled") ?: true
              val seedMails = call.argument<List<String>>("seedMailIds")
              val seedEndedEvents = call.argument<List<String>>("seedEndedEventKeys")
              val seedBlogs = call.argument<List<String>>("seedBlogIds")
              HomeBackgroundSync.configure(
                  applicationContext,
                  email,
                  enabled,
                  seedMails,
                  seedEndedEvents,
                  seedBlogs,
              )
              result.success(HomeBackgroundSync.getStatus(applicationContext))
            }
            "seedKnownItems" -> {
              val mailIds = call.argument<List<String>>("mailIds") ?: emptyList()
              val endedEventKeys =
                  call.argument<List<String>>("endedEventKeys") ?: emptyList()
              val blogIds = call.argument<List<String>>("blogIds") ?: emptyList()
              val hermesCronIds =
                  call.argument<List<String>>("hermesCronIds") ?: emptyList()
              HomeBackgroundSync.seedKnownItems(
                  applicationContext,
                  mailIds,
                  endedEventKeys,
                  blogIds,
                  hermesCronIds,
              )
              result.success(true)
            }
            "configureHermes" -> {
              val baseUrl = call.argument<String>("baseUrl") ?: ""
              val apiKey = call.argument<String>("apiKey") ?: ""
              HomeBackgroundSync.configureHermes(applicationContext, baseUrl, apiKey)
              result.success(true)
            }
            "syncNow" -> {
              syncExecutor.execute {
                val ok = HomeBackgroundSync.runSyncNow(applicationContext)
                runOnUiThread { result.success(ok) }
              }
            }
            "getSyncStatus" -> {
              result.success(HomeBackgroundSync.getStatus(applicationContext))
            }
            "clearAllLocalData" -> {
              try {
                HomeBackgroundSync.configure(
                    applicationContext,
                    null,
                    false,
                    null,
                    null,
                    null,
                )
                applicationContext
                    .getSharedPreferences("rexon_home_sync", Context.MODE_PRIVATE)
                    .edit()
                    .clear()
                    .commit()
                applicationContext
                    .getSharedPreferences("rexon_home_widgets", Context.MODE_PRIVATE)
                    .edit()
                    .clear()
                    .commit()
                RexonWidgets.updateWeatherWidgets(applicationContext)
                RexonWidgets.updateStatusWidgets(applicationContext)
                RexonWidgets.updateHermesWidgets(applicationContext)
                RexonWidgets.updateCalendarWidgets(applicationContext)
                cacheDir?.listFiles()?.forEach { f ->
                  try {
                    f.deleteRecursively()
                  } catch (_: Exception) {}
                }
              } catch (_: Exception) {}
              result.success(true)
            }
            else -> result.notImplemented()
          }
        }

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/transfer_fg")
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "update" -> {
              val title = call.argument<String>("title") ?: "Transferring"
              val body = call.argument<String>("body") ?: ""
              val progress = call.argument<Int>("progress") ?: 0
              val indeterminate = call.argument<Boolean>("indeterminate") ?: false
              TransferForegroundService.update(
                  applicationContext,
                  title,
                  body,
                  progress,
                  indeterminate,
              )
              result.success(true)
            }
            "finish" -> {
              val title = call.argument<String>("title")
              val body = call.argument<String>("body")
              val isError = call.argument<Boolean>("isError") ?: false
              TransferForegroundService.finish(applicationContext, title, body, isError)
              result.success(true)
            }
            else -> result.notImplemented()
          }
        }

    shareChannel =
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/share").apply {
          setMethodCallHandler { call, result ->
            when (call.method) {
              "getInitialShare" -> {
                val payload = pendingSharePayload
                pendingSharePayload = null
                result.success(payload)
              }
              "shareText" -> {
                val text = call.argument<String>("text")
                val subject = call.argument<String>("subject") ?: "Share link"
                if (text.isNullOrEmpty()) {
                  result.error("INVALID_TEXT", "Text is missing", null)
                  return@setMethodCallHandler
                }
                val sendIntent =
                    Intent(Intent.ACTION_SEND).apply {
                      type = "text/plain"
                      putExtra(Intent.EXTRA_TEXT, text)
                      putExtra(Intent.EXTRA_SUBJECT, subject)
                    }
                val chooser = Intent.createChooser(sendIntent, subject)
                startActivity(chooser)
                result.success(true)
              }
              else -> result.notImplemented()
            }
          }
        }

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/audio")
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "startRecord" -> {
              try {
                releaseRecorder()
                val dir = File(cacheDir, "hermes_audio").apply { mkdirs() }
                val outFile = File(dir, "rec_${System.currentTimeMillis()}.m4a")
                val rec =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                      MediaRecorder(this)
                    } else {
                      @Suppress("DEPRECATION")
                      MediaRecorder()
                    }
                rec.setAudioSource(MediaRecorder.AudioSource.MIC)
                rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                rec.setAudioEncodingBitRate(96000)
                rec.setAudioSamplingRate(44100)
                rec.setOutputFile(outFile.absolutePath)
                rec.prepare()
                rec.start()
                mediaRecorder = rec
                recordingFilePath = outFile.absolutePath
                recordingStartMs = System.currentTimeMillis()
                result.success(outFile.absolutePath)
              } catch (e: Exception) {
                releaseRecorder()
                result.error("RECORD_ERROR", e.message, null)
              }
            }
            "stopRecord" -> {
              val path = recordingFilePath
              val durationMs = (System.currentTimeMillis() - recordingStartMs).coerceAtLeast(0L)
              try {
                mediaRecorder?.stop()
              } catch (_: Exception) {}
              releaseRecorder()
              if (path != null && File(path).exists()) {
                val f = File(path)
                result.success(
                    mapOf(
                        "path" to path,
                        "name" to f.name,
                        "size" to f.length(),
                        "durationMs" to durationMs,
                    ))
              } else {
                result.success(null)
              }
            }
            "cancelRecord" -> {
              val path = recordingFilePath
              try {
                mediaRecorder?.stop()
              } catch (_: Exception) {}
              releaseRecorder()
              if (path != null) {
                try {
                  File(path).delete()
                } catch (_: Exception) {}
              }
              result.success(true)
            }
            "playAudio" -> {
              val path = call.argument<String>("path")
              if (path.isNullOrEmpty() || !File(path).exists()) {
                result.error("MISSING_FILE", "Audio file not found", null)
                return@setMethodCallHandler
              }
              try {
                releasePlayer()
                val player =
                    MediaPlayer().apply {
                      setDataSource(path)
                      prepare()
                      setOnCompletionListener { releasePlayer() }
                      start()
                    }
                mediaPlayer = player
                result.success(player.duration)
              } catch (e: Exception) {
                releasePlayer()
                result.error("PLAY_ERROR", e.message, null)
              }
            }
            "stopAudio" -> {
              releasePlayer()
              result.success(true)
            }
            else -> result.notImplemented()
          }
        }

    hermesNotifChannel =
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/hermes_notif")
            .apply {
              setMethodCallHandler { call, result ->
                when (call.method) {
                  "startBackgroundRun" -> {
                    val body = call.argument<String>("title") ?: "Processing Hermes request..."
                    TransferForegroundService.update(
                        applicationContext,
                        "Hermes working in background",
                        body,
                        0,
                        true,
                    )
                    result.success(true)
                  }
                  "stopBackgroundRun" -> {
                    TransferForegroundService.finish(applicationContext, null, null, false)
                    result.success(true)
                  }
                  "notifyReply" -> {
                    val sessionId = call.argument<String>("sessionId") ?: ""
                    val title = call.argument<String>("title") ?: "Hermes Replied"
                    val body = call.argument<String>("body") ?: ""
                    val tag = "hermes_reply_${sessionId}_${System.currentTimeMillis()}"
                    HomeBackgroundSync.postHermesNotification(
                        applicationContext,
                        sessionId,
                        title,
                        body,
                        tag,
                    )
                    result.success(true)
                  }
                  "getInitialOpenSession" -> {
                    val sid = pendingHermesSessionId
                    pendingHermesSessionId = null
                    result.success(sid)
                  }
                  else -> result.notImplemented()
                }
              }
            }

    widgetsChannel =
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/widgets")
            .apply {
              setMethodCallHandler { call, result ->
                when (call.method) {
                  "updateWeather" -> {
                    val json = call.argument<String>("json") ?: ""
                    val lat = call.argument<Double>("lat")
                    val lon = call.argument<Double>("lon")
                    val city = call.argument<String>("city")
                    if (json.isNotEmpty()) {
                      RexonWidgets.saveWeatherJson(applicationContext, json, lat, lon, city)
                    }
                    result.success(true)
                  }
                  "updateStatus" -> {
                    val json = call.argument<String>("json") ?: ""
                    if (json.isNotEmpty()) {
                      RexonWidgets.saveStatusJson(applicationContext, json)
                    }
                    result.success(true)
                  }
                  "configureStatusUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    RexonWidgets.configureStatusUrl(applicationContext, url)
                    result.success(true)
                  }
                  "updateHermes" -> {
                    val json = call.argument<String>("json") ?: ""
                    if (json.isNotEmpty()) {
                      RexonWidgets.saveHermesJson(applicationContext, json)
                    }
                    result.success(true)
                  }
                  "updateCalendar" -> {
                    val json = call.argument<String>("json") ?: ""
                    if (json.isNotEmpty()) {
                      RexonWidgets.saveCalendarJson(applicationContext, json)
                    }
                    result.success(true)
                  }
                  "getInitialWidgetRoute" -> {
                    val payload = pendingWidgetRoute
                    pendingWidgetRoute = null
                    result.success(payload)
                  }
                  else -> result.notImplemented()
                }
              }
            }

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/auth")
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "canAuthenticate" -> {
              result.success(getDeviceAuthCapabilities())
            }
            "authenticate" -> {
              val title = call.argument<String>("title") ?: "Unlock Rexon Authenticator"
              val subtitle =
                  call.argument<String>("subtitle")
                      ?: "Confirm your fingerprint, face, or device PIN/password"
              authenticateDevice(title, subtitle, result)
            }
            else -> result.notImplemented()
          }
        }

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rexon_home/music")
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "getCookies" -> {
              val url = call.argument<String>("url") ?: "https://music.youtube.com"
              try {
                val cm = CookieManager.getInstance()
                cm.flush()
                val cookie = cm.getCookie(url) ?: ""
                result.success(cookie)
              } catch (e: Exception) {
                result.error("COOKIE_ERR", e.message, null)
              }
            }
            "clearCookies" -> {
              try {
                val cm = CookieManager.getInstance()
                cm.removeAllCookies {
                  cm.flush()
                  try {
                    WebStorage.getInstance().deleteAllData()
                  } catch (_: Exception) {}
                  result.success(true)
                }
              } catch (e: Exception) {
                result.success(false)
              }
            }
            "scanLocalAudio" -> {
              syncExecutor.execute {
                val tracks = queryLocalAudioTracks()
                runOnUiThread { result.success(tracks) }
              }
            }
            "getAudioOutputInfo" -> {
              result.success(readAudioOutputInfo())
            }
            "setMediaVolume" -> {
              val level = (call.argument<Double>("volume") ?: 0.5).coerceIn(0.0, 1.0)
              setDeviceMediaVolume(level)
              result.success(readAudioOutputInfo())
            }
            "openMediaOutputPicker" -> {
              openOutputDevicePicker()
              result.success(true)
            }
            else -> result.notImplemented()
          }
        }
  }

  private fun queryLocalAudioTracks(): List<Map<String, Any>> {
    val list = mutableListOf<Map<String, Any>>()
    val projection =
        arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.IS_MUSIC,
        )
    val selection = "${MediaStore.Audio.Media.DURATION} >= ?"
    val selectionArgs = arrayOf("15000")
    val sortOrder = "${MediaStore.Audio.Media.TITLE} ASC"
    try {
      contentResolver
          .query(
              MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
              projection,
              selection,
              selectionArgs,
              sortOrder,
          )
          ?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val durCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
            val mimeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
            val isMusicCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.IS_MUSIC)

            while (cursor.moveToNext()) {
              val isMusic = cursor.getInt(isMusicCol) != 0
              val path = cursor.getString(dataCol) ?: continue
              if (!isMusic && !path.contains("Music", ignoreCase = true) && !path.contains("Download", ignoreCase = true)) {
                continue
              }
              val file = File(path)
              if (!file.exists()) continue
              val title = cursor.getString(titleCol)?.takeIf { it.isNotBlank() } ?: file.nameWithoutExtension
              val rawArtist = cursor.getString(artistCol)
              val artist =
                  if (rawArtist.isNullOrBlank() || rawArtist == "<unknown>") "Unknown Artist"
                  else rawArtist
              val rawAlbum = cursor.getString(albumCol)
              val album =
                  if (rawAlbum.isNullOrBlank() || rawAlbum == "<unknown>") "Device Storage"
                  else rawAlbum
              list.add(
                  mapOf(
                      "id" to "local_${cursor.getLong(idCol)}",
                      "title" to title,
                      "artist" to artist,
                      "album" to album,
                      "durationMs" to cursor.getLong(durCol),
                      "path" to path,
                      "size" to cursor.getLong(sizeCol),
                      "mimeType" to (cursor.getString(mimeCol) ?: "audio/mpeg"),
                  ))
            }
          }
    } catch (_: Exception) {}
    return list
  }

  private fun getDeviceAuthCapabilities(): Map<String, Any> {
    val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
    val hasDeviceLock = km?.isDeviceSecure ?: false
    val bm = BiometricManager.from(this)
    val biometricStatus =
        bm.canAuthenticate(
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.BIOMETRIC_WEAK,
        )
    val hasBiometrics = biometricStatus == BiometricManager.BIOMETRIC_SUCCESS
    val supported =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
          val combined =
              bm.canAuthenticate(
                  BiometricManager.Authenticators.BIOMETRIC_STRONG or
                      BiometricManager.Authenticators.BIOMETRIC_WEAK or
                      BiometricManager.Authenticators.DEVICE_CREDENTIAL,
              )
          combined == BiometricManager.BIOMETRIC_SUCCESS || hasDeviceLock
        } else {
          hasBiometrics || hasDeviceLock
        }
    return mapOf(
        "supported" to supported,
        "hasBiometrics" to hasBiometrics,
        "hasDeviceLock" to hasDeviceLock,
    )
  }

  private fun authenticateDevice(
      title: String,
      subtitle: String,
      result: MethodChannel.Result,
  ) {
    if (pendingAuthResult != null) {
      result.success(
          mapOf(
              "authenticated" to false,
              "errorCode" to "in_progress",
              "errorMessage" to "Authentication already in progress",
          ))
      return
    }

    val caps = getDeviceAuthCapabilities()
    if (caps["supported"] != true) {
      result.success(
          mapOf(
              "authenticated" to false,
              "needsDeviceSecurity" to true,
              "errorCode" to "no_device_lock",
              "errorMessage" to "No device PIN, password, or biometric is configured",
          ))
      return
    }

    pendingAuthResult = result
    val executor = ContextCompat.getMainExecutor(this)
    val prompt =
        BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
              override fun onAuthenticationSucceeded(
                  authResult: BiometricPrompt.AuthenticationResult,
              ) {
                val pending = pendingAuthResult
                pendingAuthResult = null
                pending?.success(mapOf("authenticated" to true))
              }

              override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                val pending = pendingAuthResult
                pendingAuthResult = null
                pending?.success(
                    mapOf(
                        "authenticated" to false,
                        "errorCode" to errorCode.toString(),
                        "errorMessage" to errString.toString(),
                    ))
              }
            },
        )

    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        val info =
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                )
                .build()
        prompt.authenticate(info)
      } else {
        @Suppress("DEPRECATION")
        val info =
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setDeviceCredentialAllowed(true)
                .build()
        prompt.authenticate(info)
      }
    } catch (e: Exception) {
      val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
      @Suppress("DEPRECATION")
      val credIntent = km?.createConfirmDeviceCredentialIntent(title, subtitle)
      if (credIntent != null) {
        @Suppress("DEPRECATION")
        startActivityForResult(credIntent, reqDeviceCredential)
      } else {
        val pending = pendingAuthResult
        pendingAuthResult = null
        pending?.success(
            mapOf(
                "authenticated" to false,
                "errorCode" to "unavailable",
                "errorMessage" to (e.message ?: "Device authentication unavailable"),
            ))
      }
    }
  }

  @Suppress("DEPRECATION")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode == reqDeviceCredential) {
      val pending = pendingAuthResult
      pendingAuthResult = null
      pending?.success(mapOf("authenticated" to (resultCode == Activity.RESULT_OK)))
    }
  }

  private fun handleWidgetRouteIntent(intent: Intent?, fromNewIntent: Boolean) {
    if (intent == null || !intent.hasExtra("open_route")) return
    val route = intent.getStringExtra("open_route") ?: return
    val sessionId = intent.getStringExtra("hermes_session_id") ?: ""
    val newChat = intent.getBooleanExtra("hermes_new_chat", false)
    intent.removeExtra("open_route")
    intent.removeExtra("hermes_session_id")
    intent.removeExtra("hermes_new_chat")
    val payload =
        mapOf(
            "route" to route,
            "sessionId" to sessionId,
            "newChat" to newChat,
        )
    if (fromNewIntent && widgetsChannel != null) {
      widgetsChannel?.invokeMethod("openWidgetRoute", payload)
    } else {
      pendingWidgetRoute = payload
    }
  }

  private fun handleHermesIntent(intent: Intent?, fromNewIntent: Boolean) {
    if (intent == null || intent.hasExtra("open_route") || !intent.hasExtra("hermes_session_id")) {
      return
    }
    val sid = intent.getStringExtra("hermes_session_id") ?: ""
    intent.removeExtra("hermes_session_id")
    if (fromNewIntent && hermesNotifChannel != null) {
      hermesNotifChannel?.invokeMethod("openSession", sid)
    } else {
      pendingHermesSessionId = sid
    }
  }

  private fun releaseRecorder() {
    try {
      mediaRecorder?.reset()
      mediaRecorder?.release()
    } catch (_: Exception) {}
    mediaRecorder = null
    recordingFilePath = null
  }

  private fun releasePlayer() {
    try {
      mediaPlayer?.stop()
    } catch (_: Exception) {}
    try {
      mediaPlayer?.release()
    } catch (_: Exception) {}
    mediaPlayer = null
  }

  override fun onDestroy() {
    releaseRecorder()
    releasePlayer()
    super.onDestroy()
  }

  private fun handleShareIntent(intent: Intent?, fromNewIntent: Boolean) {
    if (intent == null) return
    val action = intent.action ?: return
    if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

    val uris = extractUris(intent)
    if (uris.isEmpty()) return

    val target =
        when {
          intent.component?.className?.endsWith("ShareToSftpActivity") == true -> "sftp"
          intent.component?.className?.endsWith("ShareToCloudActivity") == true -> "cloud"
          intent.component?.className?.endsWith("ShareToDriveActivity") == true -> "drive"
          else -> "choose"
        }

    val stagedFiles = mutableListOf<Map<String, Any>>()
    for (uri in uris) {
      val staged = copyUriToCache(uri)
      if (staged != null) {
        stagedFiles.add(staged)
      }
    }
    if (stagedFiles.isEmpty()) return

    val payload = mapOf("target" to target, "files" to stagedFiles)

    // Clear action so configuration changes don't re-trigger the same share intent.
    intent.action = Intent.ACTION_MAIN

    if (fromNewIntent && shareChannel != null) {
      shareChannel?.invokeMethod("onShareReceived", payload)
    } else {
      pendingSharePayload = payload
    }
  }

  private fun extractUris(intent: Intent): List<Uri> {
    val result = linkedSetOf<Uri>()
    if (intent.action == Intent.ACTION_SEND) {
      val uri =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
          } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
          }
      if (uri != null) result.add(uri)
    } else if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
      val list =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
          } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
          }
      if (list != null) {
        for (u in list) {
          if (u != null) result.add(u)
        }
      }
    }

    val clip = intent.clipData
    if (result.isEmpty() && clip != null) {
      for (i in 0 until clip.itemCount) {
        val u = clip.getItemAt(i)?.uri
        if (u != null) result.add(u)
      }
    }
    return result.toList()
  }

  private fun copyUriToCache(uri: Uri): Map<String, Any>? {
    return try {
      val dir = File(cacheDir, "shared_incoming").apply { mkdirs() }
      val originalName = resolveDisplayName(uri) ?: "shared_${System.currentTimeMillis()}"
      val safeName = originalName.replace(Regex("[/\\\\:*?\"<>|]"), "_")
      val destFile = File(dir, "${System.currentTimeMillis()}_$safeName")

      contentResolver.openInputStream(uri)?.use { input ->
        FileOutputStream(destFile).use { output ->
          val buffer = ByteArray(32 * 1024)
          while (true) {
            val n = input.read(buffer)
            if (n <= 0) break
            output.write(buffer, 0, n)
          }
        }
      } ?: return null

      mapOf(
          "path" to destFile.absolutePath,
          "name" to originalName,
          "size" to destFile.length(),
      )
    } catch (_: Exception) {
      null
    }
  }

  private fun resolveDisplayName(uri: Uri): String? {
    if (uri.scheme == "file") {
      return uri.lastPathSegment
    }
    return try {
      contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
          cursor ->
        if (cursor.moveToFirst()) {
          val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
          if (idx >= 0) cursor.getString(idx) else null
        } else {
          null
        }
      }
    } catch (_: Exception) {
      uri.lastPathSegment
    }
  }

  private fun readAudioOutputInfo(): Map<String, Any> {
    return try {
      val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
      val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
      val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
      val volume = (cur.toDouble() / maxVol.toDouble()).coerceIn(0.0, 1.0)
      val fallbackPhone = "${Build.MODEL.takeIf { it.isNotBlank() } ?: "Phone"}"
      var deviceName = fallbackPhone
      var isExternal = false
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val preferred =
            outputs.firstOrNull {
              it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                  it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                  it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                  it.type == AudioDeviceInfo.TYPE_HEARING_AID ||
                  it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                  it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                  it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                  it.type == AudioDeviceInfo.TYPE_USB_DEVICE
            }
        if (preferred != null) {
          isExternal = true
          val label = preferred.productName?.toString()?.trim().orEmpty()
          deviceName =
              when {
                label.isNotEmpty() &&
                    !label.equals(Build.MODEL, ignoreCase = true) -> label
                preferred.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    preferred.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    preferred.type == AudioDeviceInfo.TYPE_USB_HEADSET ->
                  "Wired Headphones"
                else -> "Bluetooth Audio"
              }
        }
      }
      mapOf(
          "volume" to volume,
          "deviceName" to deviceName,
          "isExternal" to isExternal,
      )
    } catch (_: Exception) {
      mapOf(
          "volume" to 0.7,
          "deviceName" to "Phone",
          "isExternal" to false,
      )
    }
  }

  private fun setDeviceMediaVolume(fraction: Double) {
    try {
      val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
      val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
      val target = (fraction * maxVol).toInt().coerceIn(0, maxVol)
      am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
    } catch (_: Exception) {}
  }

  private fun openOutputDevicePicker() {
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        startActivity(Intent("android.settings.panel.action.MEDIA_OUTPUT"))
        return
      }
    } catch (_: Exception) {}
    try {
      startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
    } catch (_: Exception) {}
  }

  private fun cleanupStaleShareCache() {
    syncExecutor.execute {
      try {
        val dir = File(cacheDir, "shared_incoming")
        if (!dir.exists()) return@execute
        val cutoff = System.currentTimeMillis() - 24L * 60L * 60L * 1000L
        dir.listFiles()?.forEach { f ->
          if (f.lastModified() < cutoff) f.delete()
        }
      } catch (_: Exception) {}
    }
  }
}
