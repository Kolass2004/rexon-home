package `in`.rexonspace.rexon_home

import android.Manifest
import android.accounts.Account
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.util.Log
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.google.android.gms.tasks.Tasks
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.IOException
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max

object HomeBackgroundSync {
  private const val TAG = "RexonHomeSync"
  private const val PREFS_NAME = "rexon_home_sync"

  private const val KEY_ENABLED = "sync_enabled"
  private const val KEY_EMAIL = "account_email"
  private const val KEY_SEEN_MAILS = "seen_mail_ids"
  private const val KEY_SEEN_MAIL_ORDER = "seen_mail_order_json"
  private const val KEY_MAIL_WATERMARK_MS = "mail_watermark_ms"
  private const val KEY_MAIL_SEEDED = "mail_seeded"
  private const val KEY_CAL_SEEDED = "cal_seeded"
  private const val KEY_NOTIFIED_EVENTS = "notified_event_keys"
  private const val KEY_NOTIFIED_EVENTS_ORDER = "notified_event_order_json"
  private const val KEY_SEEN_BLOGS = "seen_blog_ids"
  private const val KEY_SEEN_BLOGS_ORDER = "seen_blog_order_json"
  private const val KEY_BLOG_SEEDED = "blog_seeded"
  private const val KEY_HERMES_URL = "hermes_base_url"
  private const val KEY_HERMES_KEY = "hermes_api_key"
  private const val KEY_SEEN_HERMES_CRONS = "seen_hermes_cron_ids"
  private const val KEY_SEEN_HERMES_CRONS_ORDER = "seen_hermes_cron_order_json"
  private const val KEY_HERMES_CRON_SEEDED = "hermes_cron_seeded"
  private const val KEY_HERMES_JOB_RUNS = "hermes_job_last_runs_json"
  private const val KEY_LAST_SYNC_MS = "last_sync_ms"
  private const val KEY_INTENT_SECRET = "internal_intent_secret"
  const val EXTRA_INTERNAL_TOKEN = "rexon_internal_token"

  private const val DEFAULT_HERMES_URL = "https://hermes-api.rexonspace.in"
  private const val DEFAULT_HERMES_KEY =
      "397b23697428ef08a040f4744b4af3debce9bfaea0248acdbf776c94273139a0"

  private const val CHANNEL_EVENTS = "rexon_events"
  private const val CHANNEL_MAIL = "rexon_mail"
  private const val CHANNEL_BLOGS = "rexon_blogs"
  private const val CHANNEL_HERMES = "rexon_hermes"

  private const val REQ_PERIODIC_SYNC = 1001
  private const val REQ_EVENT_WAKE = 1002
  private const val ONE_MINUTE_MS = 60L * 1000L
  private const val THIRTY_MINUTES_MS = 30L * 60L * 1000L
  private const val MAX_SEEN_MAIL_IDS = 300
  // Lock only fast SharedPreferences read/commit sections (<2ms); never block across network calls.
  private val prefsLock = Any()
  private val syncRunning = AtomicBoolean(false)

  private val SCOPES =
      listOf(
          Scope("https://www.googleapis.com/auth/calendar.readonly"),
          Scope("https://www.googleapis.com/auth/gmail.readonly"),
      )

  private fun loadOrderedIds(
      prefs: android.content.SharedPreferences,
      jsonKey: String,
      legacySetKey: String,
  ): LinkedHashSet<String> {
    val result = LinkedHashSet<String>()
    val jsonRaw = prefs.getString(jsonKey, null)
    if (!jsonRaw.isNullOrEmpty()) {
      try {
        val arr = JSONArray(jsonRaw)
        for (i in 0 until arr.length()) {
          val id = arr.optString(i, "")
          if (id.isNotEmpty()) result.add(id)
        }
      } catch (_: Exception) {}
    }
    // Migrate legacy unordered StringSet once without dropping entries.
    val legacy = prefs.getStringSet(legacySetKey, null)
    if (!legacy.isNullOrEmpty()) {
      for (id in legacy) {
        if (id.isNotEmpty()) result.add(id)
      }
    }
    return result
  }

  private fun trimOrderedIds(ids: LinkedHashSet<String>, limit: Int): List<String> {
    if (ids.size <= limit) return ids.toList()
    val list = ids.toList()
    return list.subList(list.size - limit, list.size)
  }

  fun getInternalIntentToken(context: Context): String {
    synchronized(prefsLock) {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val existing = prefs.getString(KEY_INTENT_SECRET, null)
      if (!existing.isNullOrEmpty()) return existing
      val generated = UUID.randomUUID().toString()
      prefs.edit().putString(KEY_INTENT_SECRET, generated).commit()
      return generated
    }
  }

  fun attachInternalToken(context: Context, intent: Intent): Intent {
    return intent.putExtra(EXTRA_INTERNAL_TOKEN, getInternalIntentToken(context))
  }

  fun isValidInternalIntent(context: Context, intent: Intent?): Boolean {
    val supplied = intent?.getStringExtra(EXTRA_INTERNAL_TOKEN) ?: return false
    if (supplied.isEmpty()) return false
    val expected = getInternalIntentToken(context)
    return MessageDigest.isEqual(
        supplied.toByteArray(Charsets.UTF_8),
        expected.toByteArray(Charsets.UTF_8),
    )
  }

  fun configure(
      context: Context,
      email: String?,
      enabled: Boolean,
      seedMailIds: List<String>?,
      seedEndedEventKeys: List<String>?,
      seedBlogIds: List<String>? = null,
  ) {
    synchronized(prefsLock) {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val prevEmail = prefs.getString(KEY_EMAIL, null)
      val accountChanged = !email.isNullOrEmpty() && prevEmail != null && prevEmail != email

      val seenMails =
          if (accountChanged) LinkedHashSet()
          else loadOrderedIds(prefs, KEY_SEEN_MAIL_ORDER, KEY_SEEN_MAILS)
      val notifiedEvents =
          if (accountChanged) LinkedHashSet()
          else loadOrderedIds(prefs, KEY_NOTIFIED_EVENTS_ORDER, KEY_NOTIFIED_EVENTS)
      val seenBlogs = loadOrderedIds(prefs, KEY_SEEN_BLOGS_ORDER, KEY_SEEN_BLOGS)

      var mailSeeded = if (accountChanged) false else prefs.getBoolean(KEY_MAIL_SEEDED, false)
      var mailWatermarkMs = if (accountChanged) 0L else prefs.getLong(KEY_MAIL_WATERMARK_MS, 0L)
      var calSeeded = if (accountChanged) false else prefs.getBoolean(KEY_CAL_SEEDED, false)
      var blogSeeded = prefs.getBoolean(KEY_BLOG_SEEDED, false)

      if (!seedMailIds.isNullOrEmpty()) {
        for (id in seedMailIds) {
          if (id.isNotEmpty()) seenMails.add(id)
        }
        mailSeeded = true
        if (mailWatermarkMs <= 0L) {
          mailWatermarkMs = System.currentTimeMillis()
        }
      }
      if (!seedEndedEventKeys.isNullOrEmpty()) {
        for (k in seedEndedEventKeys) {
          if (k.isNotEmpty()) notifiedEvents.add(k)
        }
        calSeeded = true
      }
      if (!seedBlogIds.isNullOrEmpty()) {
        for (id in seedBlogIds) {
          if (id.isNotEmpty()) seenBlogs.add(id)
        }
        blogSeeded = true
      }

      val trimmedMails = trimOrderedIds(seenMails, MAX_SEEN_MAIL_IDS)
      val trimmedEvents = trimOrderedIds(notifiedEvents, 120)
      val trimmedBlogs = trimOrderedIds(seenBlogs, 150)

      prefs
          .edit()
          .putBoolean(KEY_ENABLED, enabled)
          .putString(KEY_EMAIL, email)
          .putString(KEY_SEEN_MAIL_ORDER, JSONArray(trimmedMails).toString())
          .remove(KEY_SEEN_MAILS)
          .putLong(KEY_MAIL_WATERMARK_MS, mailWatermarkMs)
          .putString(KEY_NOTIFIED_EVENTS_ORDER, JSONArray(trimmedEvents).toString())
          .remove(KEY_NOTIFIED_EVENTS)
          .putString(KEY_SEEN_BLOGS_ORDER, JSONArray(trimmedBlogs).toString())
          .remove(KEY_SEEN_BLOGS)
          .putBoolean(KEY_MAIL_SEEDED, mailSeeded)
          .putBoolean(KEY_CAL_SEEDED, calSeeded)
          .putBoolean(KEY_BLOG_SEEDED, blogSeeded)
          .commit()

      if (enabled) {
        ensureChannels(context)
        scheduleAlarm(context, REQ_PERIODIC_SYNC, System.currentTimeMillis() + ONE_MINUTE_MS)
      } else {
        cancelAlarms(context)
      }
    }
  }

  fun seedKnownItems(
      context: Context,
      mailIds: List<String>,
      endedEventKeys: List<String>,
      blogIds: List<String> = emptyList(),
      hermesCronIds: List<String> = emptyList(),
  ) {
    synchronized(prefsLock) {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val seenMails = loadOrderedIds(prefs, KEY_SEEN_MAIL_ORDER, KEY_SEEN_MAILS)
      val notifiedEvents = loadOrderedIds(prefs, KEY_NOTIFIED_EVENTS_ORDER, KEY_NOTIFIED_EVENTS)
      val seenBlogs = loadOrderedIds(prefs, KEY_SEEN_BLOGS_ORDER, KEY_SEEN_BLOGS)
      val seenCrons =
          loadOrderedIds(prefs, KEY_SEEN_HERMES_CRONS_ORDER, KEY_SEEN_HERMES_CRONS)

      var mailWatermarkMs = prefs.getLong(KEY_MAIL_WATERMARK_MS, 0L)
      if (mailIds.isNotEmpty()) {
        for (id in mailIds) {
          if (id.isNotEmpty()) seenMails.add(id)
        }
        if (mailWatermarkMs <= 0L) {
          mailWatermarkMs = System.currentTimeMillis()
        }
      }
      for (k in endedEventKeys) {
        if (k.isNotEmpty()) notifiedEvents.add(k)
      }
      for (id in blogIds) {
        if (id.isNotEmpty()) seenBlogs.add(id)
      }
      for (id in hermesCronIds) {
        if (id.isNotEmpty()) seenCrons.add(id)
      }

      val trimmedMails = trimOrderedIds(seenMails, MAX_SEEN_MAIL_IDS)
      val trimmedEvents = trimOrderedIds(notifiedEvents, 120)
      val trimmedBlogs = trimOrderedIds(seenBlogs, 150)
      val trimmedCrons = trimOrderedIds(seenCrons, 150)

      prefs
          .edit()
          .putString(KEY_SEEN_MAIL_ORDER, JSONArray(trimmedMails).toString())
          .remove(KEY_SEEN_MAILS)
          .putLong(KEY_MAIL_WATERMARK_MS, mailWatermarkMs)
          .putString(KEY_NOTIFIED_EVENTS_ORDER, JSONArray(trimmedEvents).toString())
          .remove(KEY_NOTIFIED_EVENTS)
          .putString(KEY_SEEN_BLOGS_ORDER, JSONArray(trimmedBlogs).toString())
          .remove(KEY_SEEN_BLOGS)
          .putString(KEY_SEEN_HERMES_CRONS_ORDER, JSONArray(trimmedCrons).toString())
          .remove(KEY_SEEN_HERMES_CRONS)
          .putBoolean(KEY_MAIL_SEEDED, prefs.getBoolean(KEY_MAIL_SEEDED, false) || mailIds.isNotEmpty())
          .putBoolean(KEY_CAL_SEEDED, prefs.getBoolean(KEY_CAL_SEEDED, false) || endedEventKeys.isNotEmpty())
          .putBoolean(KEY_BLOG_SEEDED, prefs.getBoolean(KEY_BLOG_SEEDED, false) || blogIds.isNotEmpty())
          .putBoolean(KEY_HERMES_CRON_SEEDED, prefs.getBoolean(KEY_HERMES_CRON_SEEDED, false) || hermesCronIds.isNotEmpty())
          .commit()
    }
  }

  fun configureHermes(context: Context, baseUrl: String, apiKey: String) {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    prefs
        .edit()
        .putString(KEY_HERMES_URL, baseUrl.trim().trimEnd('/').ifEmpty { DEFAULT_HERMES_URL })
        .putString(KEY_HERMES_KEY, apiKey.trim().ifEmpty { DEFAULT_HERMES_KEY })
        .apply()
  }

  fun postHermesNotification(
      context: Context,
      sessionId: String,
      title: String,
      body: String,
      notifTag: String,
  ) {
    ensureChannels(context)
    val launch =
        appLaunchIntent(context)?.apply {
          addFlags(
              Intent.FLAG_ACTIVITY_SINGLE_TOP or
                  Intent.FLAG_ACTIVITY_CLEAR_TOP or
                  Intent.FLAG_ACTIVITY_NEW_TASK)
          putExtra("hermes_session_id", sessionId)
        }
    postNotification(
        context = context,
        channelId = CHANNEL_HERMES,
        notifId = 0x04000000 or (notifTag.hashCode() and 0x00FFFFFF),
        title = title,
        body = body,
        contentIntent = launch,
    )
  }

  fun getStatus(context: Context): Map<String, Any> {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    return mapOf(
        "enabled" to prefs.getBoolean(KEY_ENABLED, true),
        "lastSyncMs" to prefs.getLong(KEY_LAST_SYNC_MS, 0L),
        "hasNotificationPermission" to canPostNotifications(context),
        "email" to (prefs.getString(KEY_EMAIL, "") ?: ""),
    )
  }

  fun rescheduleFromBoot(context: Context) {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val enabled = prefs.getBoolean(KEY_ENABLED, false)
    if (enabled) {
      ensureChannels(context)
      scheduleAlarm(context, REQ_PERIODIC_SYNC, System.currentTimeMillis() + 15_000L)
    }
  }

  private fun isNetworkConnected(context: Context): Boolean {
    return try {
      val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
          ?: return true
      val net = cm.activeNetwork ?: return false
      val caps = cm.getNetworkCapabilities(net) ?: return false
      caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    } catch (_: Exception) {
      true
    }
  }

  fun runSyncNow(context: Context): Boolean {
    val enabled: Boolean
    val email: String?
    synchronized(prefsLock) {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      enabled = prefs.getBoolean(KEY_ENABLED, false)
      email = prefs.getString(KEY_EMAIL, null)
    }
    if (!enabled) {
      cancelAlarms(context)
      return false
    }

    ensureChannels(context)

    val nowMs = System.currentTimeMillis()
    // Schedule next 1-minute run upfront so even a network blip preserves the cadence.
    scheduleAlarm(context, REQ_PERIODIC_SYNC, nowMs + ONE_MINUTE_MS)

    if (!syncRunning.compareAndSet(false, true)) {
      return false
    }

    try {
      if (!isNetworkConnected(context)) {
        return false
      }

      var anySuccess = false

      try {
        RexonWidgets.fetchWeatherToStore(context)
      } catch (e: Exception) {
        Log.w(TAG, "Widget weather sync error: ${e.message}")
      }

      try {
        RexonWidgets.fetchStatusToStore(context)
      } catch (e: Exception) {
        Log.w(TAG, "Widget status sync error: ${e.message}")
      }

      try {
        syncBlogs(context)
        anySuccess = true
      } catch (e: Exception) {
        Log.w(TAG, "Blog sync error: ${e.message}")
      }

      try {
        syncHermesCronMessages(context)
        anySuccess = true
      } catch (e: Exception) {
        Log.w(TAG, "Hermes cron sync error: ${e.message}")
      }

      if (!email.isNullOrEmpty()) {
        val token = fetchSilentToken(context, email)
        if (token != null) {
          anySuccess = true
          var nextEventWakeMs: Long? = null
          try {
            nextEventWakeMs = syncCalendarEvents(context, token, nowMs)
          } catch (e: Exception) {
            Log.w(TAG, "Calendar sync error: ${e.message}")
          }

          try {
            syncGmailMessages(context, token, nowMs)
          } catch (e: Exception) {
            Log.w(TAG, "Gmail sync error: ${e.message}")
          }

          if (nextEventWakeMs != null && nextEventWakeMs > System.currentTimeMillis()) {
            scheduleAlarm(context, REQ_EVENT_WAKE, nextEventWakeMs)
          }
        }
      }

      synchronized(prefsLock) {
        context
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putLong(KEY_LAST_SYNC_MS, System.currentTimeMillis())
            .apply()
      }
      try {
        RexonWidgets.updateAllWidgets(context)
      } catch (_: Exception) {}
      return anySuccess
    } finally {
      syncRunning.set(false)
    }
  }

  private fun fetchSilentToken(context: Context, email: String): String? {
    return try {
      val request =
          AuthorizationRequest.builder()
              .setRequestedScopes(SCOPES)
              .setAccount(Account(email, "com.google"))
              .build()
      val result =
          Tasks.await(
              Identity.getAuthorizationClient(context).authorize(request),
              5,
              TimeUnit.SECONDS,
          )
      if (result.hasResolution()) null else result.accessToken
    } catch (e: Exception) {
      Log.w(TAG, "Silent token fetch failed: ${e.message}")
      null
    }
  }

  private fun syncCalendarEvents(context: Context, token: String, nowMs: Long): Long? {
    val startOfToday = Calendar.getInstance().apply {
      timeInMillis = nowMs
      set(Calendar.HOUR_OF_DAY, 0)
      set(Calendar.MINUTE, 0)
      set(Calendar.SECOND, 0)
      set(Calendar.MILLISECOND, 0)
    }
    val startOfTomorrow = Calendar.getInstance().apply {
      timeInMillis = startOfToday.timeInMillis
      add(Calendar.DAY_OF_MONTH, 1)
    }

    val startMs = startOfToday.timeInMillis
    val tomorrowMs = startOfTomorrow.timeInMillis

    val url =
        "https://www.googleapis.com/calendar/v3/calendars/primary/events" +
            "?timeMin=${URLEncoder.encode(toRfc3339Local(startMs), "UTF-8")}" +
            "&timeMax=${URLEncoder.encode(toRfc3339Local(tomorrowMs), "UTF-8")}" +
            "&singleEvents=true&orderBy=startTime&maxResults=50"

    val body = httpGetJson(url, token) ?: return null
    val root = JSONObject(body)
    val items = root.optJSONArray("items") ?: JSONArray()

    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val notified: LinkedHashSet<String>
    val calSeeded: Boolean
    synchronized(prefsLock) {
      notified = loadOrderedIds(prefs, KEY_NOTIFIED_EVENTS_ORDER, KEY_NOTIFIED_EVENTS)
      calSeeded = prefs.getBoolean(KEY_CAL_SEEDED, false)
    }

    var earliestWake: Long? = null
    val widgetEvents = JSONArray()
    var nextEventTitle: String? = null
    var nextEventMeta: String? = null

    for (i in 0 until items.length()) {
      val ev = items.optJSONObject(i) ?: continue
      if (ev.optString("status") == "cancelled") continue

      val startObj = ev.optJSONObject("start") ?: continue
      val endObj = ev.optJSONObject("end")
      val startDt = startObj.optString("dateTime", "")
      if (startDt.isEmpty()) continue // Skip all-day events for timed reminders

      val evStartMs = parseRfc3339Ms(startDt) ?: continue
      val endDt = endObj?.optString("dateTime", "") ?: ""
      val evEndMs = if (endDt.isNotEmpty()) parseRfc3339Ms(endDt) else null

      // Ensure event belongs strictly to today (or started earlier and overlaps today).
      val startsToday = evStartMs in startMs until tomorrowMs
      val overlapsToday = evStartMs < startMs && evEndMs != null && evEndMs > startMs
      if (!startsToday && !overlapsToday) continue

      val id = ev.optString("id", evStartMs.toString())
      val title = ev.optString("summary", "Calendar Event").ifEmpty { "Calendar Event" }
      val location = ev.optString("location", "").trim()

      val evStatus =
          when {
            nowMs < evStartMs -> "UPCOMING"
            evEndMs != null && nowMs > evEndMs -> "ENDED"
            else -> "ONGOING"
          }
      val timeRange =
          if (evEndMs != null) "${formatHHmm(evStartMs)}-${formatHHmm(evEndMs)}"
          else formatHHmm(evStartMs)
      widgetEvents.put(
          JSONObject().apply {
            put("title", title)
            put("timeRange", timeRange)
            put("status", evStatus)
            put("location", location)
          })
      if (nextEventTitle == null && (evStatus == "ONGOING" || evStatus == "UPCOMING")) {
        nextEventTitle = title
        nextEventMeta = formatHHmm(evStartMs)
      }

      // 1) Upcoming event within 30 minutes
      if (evStartMs > nowMs) {
        val diff = evStartMs - nowMs
        val upcomingKey = "upcoming_${id}_${evStartMs}"
        if (diff <= THIRTY_MINUTES_MS) {
          if (!notified.contains(upcomingKey)) {
            val minsLeft = max(1L, (diff + 59_999L) / 60_000L)
            val locSuffix = if (location.isNotEmpty()) " • $location" else ""
            postNotification(
                context = context,
                channelId = CHANNEL_EVENTS,
                notifId = 0x01000000 or (upcomingKey.hashCode() and 0x00FFFFFF),
                title = "Upcoming in $minsLeft min: $title",
                body = "Starts at ${formatHHmm(evStartMs)}$locSuffix",
                contentIntent = appLaunchIntent(context),
            )
            notified.add(upcomingKey)
          }
        } else {
          val triggerAt = evStartMs - THIRTY_MINUTES_MS
          if (earliestWake == null || triggerAt < earliestWake) {
            earliestWake = triggerAt
          }
        }
      }

      // 2) Event ended
      if (evEndMs != null) {
        if (nowMs >= evEndMs && evEndMs >= startMs) {
          val endedKey = "ended_${id}_${evStartMs}"
          if (!notified.contains(endedKey)) {
            val recentlyEnded = (nowMs - evEndMs) <= 20L * 60L * 1000L
            if (calSeeded || recentlyEnded) {
              postNotification(
                  context = context,
                  channelId = CHANNEL_EVENTS,
                  notifId = 0x01000000 or (endedKey.hashCode() and 0x00FFFFFF),
                  title = "Event Ended: $title",
                  body = "Ended at ${formatHHmm(evEndMs)}",
                  contentIntent = appLaunchIntent(context),
              )
            }
            notified.add(endedKey)
          }
        } else if (evEndMs > nowMs) {
          if (earliestWake == null || evEndMs < earliestWake) {
            earliestWake = evEndMs
          }
        }
      }
    }

    synchronized(prefsLock) {
      val merged = loadOrderedIds(prefs, KEY_NOTIFIED_EVENTS_ORDER, KEY_NOTIFIED_EVENTS)
      merged.addAll(notified)
      val trimmed = trimOrderedIds(merged, 120)
      prefs
          .edit()
          .putString(KEY_NOTIFIED_EVENTS_ORDER, JSONArray(trimmed).toString())
          .remove(KEY_NOTIFIED_EVENTS)
          .putBoolean(KEY_CAL_SEEDED, true)
          .commit()
    }

    val todayLabel = SimpleDateFormat("EEE, MMM d", Locale.US).format(Date(nowMs)).uppercase(Locale.US)
    val calJson =
        JSONObject().apply {
          put("dateLabel", todayLabel)
          put("totalCount", widgetEvents.length())
          put("nextTitle", nextEventTitle ?: if (widgetEvents.length() > 0) widgetEvents.optJSONObject(0)?.optString("title", "Events today") else "No events today")
          put("nextMeta", "${nextEventMeta ?: todayLabel} • ${widgetEvents.length()} TODAY")
          put("events", widgetEvents)
        }
    RexonWidgets.saveCalendarJson(context, calJson.toString(), updateWidgets = false)

    return earliestWake
  }

  private fun syncGmailMessages(
      context: Context,
      token: String,
      nowMs: Long,
  ) {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val seen: LinkedHashSet<String>
    val seeded: Boolean
    val watermarkMs: Long
    synchronized(prefsLock) {
      seen = loadOrderedIds(prefs, KEY_SEEN_MAIL_ORDER, KEY_SEEN_MAILS)
      seeded = prefs.getBoolean(KEY_MAIL_SEEDED, false)
      watermarkMs = prefs.getLong(KEY_MAIL_WATERMARK_MS, 0L)
    }

    // Establish a clean high-water mark baseline on first sync / upgrade without
    // flooding notifications for existing unread messages.
    if (!seeded || watermarkMs <= 0L) {
      val baselineUrl =
          "https://www.googleapis.com/gmail/v1/users/me/messages" +
              "?maxResults=25&q=${URLEncoder.encode("in:inbox", "UTF-8")}"
      val baseBody = httpGetJson(baselineUrl, token) ?: return
      val baseMsgs = JSONObject(baseBody).optJSONArray("messages") ?: JSONArray()
      val baseIds = mutableListOf<String>()
      for (i in 0 until baseMsgs.length()) {
        val id = baseMsgs.optJSONObject(i)?.optString("id", "") ?: ""
        if (id.isNotEmpty()) baseIds.add(id)
      }
      var newestMs = nowMs
      if (baseIds.isNotEmpty()) {
        val topDetailUrl =
            "https://www.googleapis.com/gmail/v1/users/me/messages/${baseIds.first()}?format=minimal"
        val topDetail = httpGetJson(topDetailUrl, token)
        if (topDetail != null) {
          val internalMs = JSONObject(topDetail).optString("internalDate", "").toLongOrNull()
          if (internalMs != null && internalMs > newestMs) {
            newestMs = internalMs
          }
        }
      }
      synchronized(prefsLock) {
        val merged = loadOrderedIds(prefs, KEY_SEEN_MAIL_ORDER, KEY_SEEN_MAILS)
        for (id in baseIds.asReversed()) {
          merged.add(id)
        }
        val trimmed = trimOrderedIds(merged, MAX_SEEN_MAIL_IDS)
        prefs
            .edit()
            .putString(KEY_SEEN_MAIL_ORDER, JSONArray(trimmed).toString())
            .remove(KEY_SEEN_MAILS)
            .putLong(KEY_MAIL_WATERMARK_MS, max(watermarkMs, newestMs))
            .putBoolean(KEY_MAIL_SEEDED, true)
            .commit()
      }
      return
    }

    // Query strictly recent unread inbox mail near the high-water mark (2 min buffer for indexing).
    val queryAfterSec = max(0L, (watermarkMs - 120_000L) / 1000L)
    val listUrl =
        "https://www.googleapis.com/gmail/v1/users/me/messages" +
            "?maxResults=25&q=${URLEncoder.encode("in:inbox is:unread after:$queryAfterSec", "UTF-8")}"

    val listBody = httpGetJson(listUrl, token) ?: return
    val listRoot = JSONObject(listBody)
    val msgs = listRoot.optJSONArray("messages") ?: return

    val fetchedIds = mutableListOf<String>()
    for (i in 0 until msgs.length()) {
      val id = msgs.optJSONObject(i)?.optString("id", "") ?: ""
      if (id.isNotEmpty()) fetchedIds.add(id)
    }

    // Skip anything already seen and inspect remaining candidates.
    val candidates = fetchedIds.filter { !seen.contains(it) }
    var nextWatermarkMs = watermarkMs
    data class NewMailAlert(
        val id: String,
        val threadId: String,
        val sender: String,
        val fromRaw: String,
        val subject: String,
        val snippet: String,
        val internalMs: Long,
    )
    val newAlerts = mutableListOf<NewMailAlert>()

    for (id in candidates) {
      val detailUrl =
          "https://www.googleapis.com/gmail/v1/users/me/messages/$id" +
              "?format=metadata&metadataHeaders=Subject&metadataHeaders=From"
      val detailBody = httpGetJson(detailUrl, token) ?: continue
      val data = JSONObject(detailBody)

      // Mark seen once metadata is successfully read so we never re-check on future ticks.
      seen.add(id)

      val internalMs = data.optString("internalDate", "").toLongOrNull() ?: continue
      if (internalMs > nextWatermarkMs) {
        nextWatermarkMs = internalMs
      }

      // Only notify if the message actually arrived AFTER our high-water mark.
      if (internalMs <= watermarkMs) continue

      val labelArr = data.optJSONArray("labelIds") ?: JSONArray()
      var hasInbox = false
      var isUnread = false
      for (li in 0 until labelArr.length()) {
        when (labelArr.optString(li)) {
          "INBOX" -> hasInbox = true
          "UNREAD" -> isUnread = true
        }
      }
      if (!hasInbox || !isUnread) continue

      val threadId = data.optString("threadId", id).ifEmpty { id }
      val payload = data.optJSONObject("payload")
      val headers = payload?.optJSONArray("headers") ?: JSONArray()

      var fromRaw = ""
      var subject = "(No subject)"
      for (h in 0 until headers.length()) {
        val obj = headers.optJSONObject(h) ?: continue
        when (obj.optString("name").lowercase(Locale.US)) {
          "from" -> fromRaw = obj.optString("value", "")
          "subject" -> subject = obj.optString("value", "").ifEmpty { "(No subject)" }
        }
      }

      val sender =
          if (fromRaw.contains("<")) fromRaw.substringBefore("<").replace("\"", "").trim()
          else fromRaw.trim()
      val cleanSender = if (sender.isEmpty()) "New Email" else decodeHtmlEntities(sender)
      val cleanFromRaw = decodeHtmlEntities(fromRaw.trim())
      val cleanSubject = decodeHtmlEntities(subject)
      val cleanSnippet = decodeHtmlEntities(data.optString("snippet", "").trim())
      newAlerts.add(
          NewMailAlert(
              id = id,
              threadId = threadId,
              sender = cleanSender,
              fromRaw = cleanFromRaw,
              subject = cleanSubject,
              snippet = cleanSnippet,
              internalMs = internalMs,
          ),
      )
    }

    // Notify newest genuine arrivals (ordered oldest -> newest so latest lands on top).
    val toNotify = newAlerts.sortedBy { it.internalMs }.takeLast(6)
    for (alert in toNotify) {
      val openIntent =
          attachInternalToken(
              context,
              Intent(context, MainActivity::class.java).apply {
                flags =
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("open_route", "email_detail")
                putExtra("mail_id", alert.id)
                putExtra("mail_thread_id", alert.threadId)
                putExtra("mail_from", alert.fromRaw)
                putExtra("mail_subject", alert.subject)
                putExtra("mail_snippet", alert.snippet)
              },
          )

      postNotification(
          context = context,
          channelId = CHANNEL_MAIL,
          notifId = 0x02000000 or (("mail_${alert.id}").hashCode() and 0x00FFFFFF),
          title = alert.sender,
          body = alert.subject,
          contentIntent = openIntent,
          fallbackIntent = appLaunchIntent(context),
      )
    }

    // Merge and persist atomically without overwriting IDs added by concurrent configure/seed calls.
    synchronized(prefsLock) {
      val merged = loadOrderedIds(prefs, KEY_SEEN_MAIL_ORDER, KEY_SEEN_MAILS)
      for (id in fetchedIds.asReversed()) {
        merged.add(id)
      }
      for (id in seen) {
        merged.add(id)
      }
      val trimmed = trimOrderedIds(merged, MAX_SEEN_MAIL_IDS)
      val curWatermark = prefs.getLong(KEY_MAIL_WATERMARK_MS, 0L)
      prefs
          .edit()
          .putString(KEY_SEEN_MAIL_ORDER, JSONArray(trimmed).toString())
          .remove(KEY_SEEN_MAILS)
          .putLong(KEY_MAIL_WATERMARK_MS, max(curWatermark, nextWatermarkMs))
          .putBoolean(KEY_MAIL_SEEDED, true)
          .commit()
    }
  }

  private fun syncBlogs(context: Context) {
    val body = httpGetJson("https://www.rexonspace.in/api/blogs?published=true", null) ?: return
    val root = JSONObject(body)
    val data = root.optJSONArray("data") ?: return

    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val seen: LinkedHashSet<String>
    val seeded: Boolean
    synchronized(prefsLock) {
      seen = loadOrderedIds(prefs, KEY_SEEN_BLOGS_ORDER, KEY_SEEN_BLOGS)
      seeded = prefs.getBoolean(KEY_BLOG_SEEDED, false)
    }

    val allKeys = mutableListOf<String>()
    val newPosts = mutableListOf<Triple<String, String, String>>() // (key, title, meta)

    for (i in 0 until data.length()) {
      val obj = data.optJSONObject(i) ?: continue
      val id = obj.optString("id", "").trim()
      val slug = obj.optString("slug", "").trim()
      val key = id.ifEmpty { slug }
      if (key.isEmpty()) continue
      allKeys.add(key)

      if (seeded && !seen.contains(key)) {
        val title = decodeHtmlEntities(obj.optString("title", "New Blog Post").trim())
        val cat = obj.optString("category", "BLOG").trim().uppercase(Locale.US)
        val readTime = obj.optString("readTime", "").trim().uppercase(Locale.US)
        val meta = if (readTime.isNotEmpty()) "$cat • $readTime" else cat
        newPosts.add(Triple(key, title, meta))
      }
    }

    if (seeded) {
      for ((key, title, meta) in newPosts.take(3)) {
        postNotification(
            context = context,
            channelId = CHANNEL_BLOGS,
            notifId = 0x03000000 or (("blog_$key").hashCode() and 0x00FFFFFF),
            title = "New Blog Published",
            body = "$title ($meta)",
            contentIntent = appLaunchIntent(context),
        )
      }
    }

    synchronized(prefsLock) {
      val merged = loadOrderedIds(prefs, KEY_SEEN_BLOGS_ORDER, KEY_SEEN_BLOGS)
      for (key in allKeys.asReversed()) {
        merged.add(key)
      }
      val trimmed = trimOrderedIds(merged, 150)
      prefs
          .edit()
          .putString(KEY_SEEN_BLOGS_ORDER, JSONArray(trimmed).toString())
          .remove(KEY_SEEN_BLOGS)
          .putBoolean(KEY_BLOG_SEEDED, true)
          .commit()
    }
  }

  private fun syncHermesCronMessages(context: Context) {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val baseUrl =
        (prefs.getString(KEY_HERMES_URL, DEFAULT_HERMES_URL) ?: DEFAULT_HERMES_URL).trimEnd('/')
    val apiKey = prefs.getString(KEY_HERMES_KEY, DEFAULT_HERMES_KEY) ?: DEFAULT_HERMES_KEY
    if (baseUrl.isEmpty() || apiKey.isEmpty()) return

    // 1. Poll completed cron sessions
    try {
      val sessionsBody = httpGetJson("$baseUrl/api/sessions?source=cron&limit=15", apiKey)
      if (sessionsBody != null) {
        val root = JSONObject(sessionsBody)
        val data = root.optJSONArray("data") ?: JSONArray()
        val seen: LinkedHashSet<String>
        val seeded: Boolean
        synchronized(prefsLock) {
          seen = loadOrderedIds(prefs, KEY_SEEN_HERMES_CRONS_ORDER, KEY_SEEN_HERMES_CRONS)
          seeded = prefs.getBoolean(KEY_HERMES_CRON_SEEDED, false)
        }
        val allIds = mutableListOf<String>()

        for (i in 0 until data.length()) {
          val obj = data.optJSONObject(i) ?: continue
          val id = obj.optString("id", "").trim()
          if (id.isEmpty()) continue
          allIds.add(id)
          if (obj.isNull("ended_at")) continue

          if (seeded && !seen.contains(id)) {
            val title = obj.optString("title", "Cron Run").trim().ifEmpty { "Cron Run" }
            val preview = obj.optString("preview", "").trim()
            val msgText = fetchHermesLastReply(baseUrl, apiKey, id) ?: preview.ifEmpty { "Completed" }
            val clipped = if (msgText.length > 260) "${msgText.take(257)}..." else msgText
            postHermesNotification(
                context = context,
                sessionId = id,
                title = "Hermes Cron: $title",
                body = clipped,
                notifTag = "hermes_cron_$id",
            )
          }
        }

        synchronized(prefsLock) {
          val merged = loadOrderedIds(prefs, KEY_SEEN_HERMES_CRONS_ORDER, KEY_SEEN_HERMES_CRONS)
          for (id in allIds.asReversed()) {
            merged.add(id)
          }
          val trimmed = trimOrderedIds(merged, 150)
          prefs
              .edit()
              .putString(KEY_SEEN_HERMES_CRONS_ORDER, JSONArray(trimmed).toString())
              .remove(KEY_SEEN_HERMES_CRONS)
              .putBoolean(KEY_HERMES_CRON_SEEDED, true)
              .commit()
        }
      }
    } catch (e: Exception) {
      Log.w(TAG, "Hermes sessions sync error: ${e.message}")
    }

    // 2. Also surface failed scheduled jobs whose last_run_at just updated
    try {
      val jobsBody = httpGetJson("$baseUrl/api/jobs", apiKey)
      if (jobsBody != null) {
        val root = JSONObject(jobsBody)
        val jobs = root.optJSONArray("jobs") ?: JSONArray()
        val prevRaw = prefs.getString(KEY_HERMES_JOB_RUNS, null)
        val prevMap =
            try {
              if (!prevRaw.isNullOrEmpty()) JSONObject(prevRaw) else JSONObject()
            } catch (_: Exception) {
              JSONObject()
            }
        val hasBaseline = prevMap.length() > 0
        val nextMap = JSONObject()

        for (i in 0 until jobs.length()) {
          val job = jobs.optJSONObject(i) ?: continue
          val jobId = job.optString("id", "").trim()
          val lastRun = job.optString("last_run_at", "").trim()
          if (jobId.isEmpty() || lastRun.isEmpty()) continue
          nextMap.put(jobId, lastRun)

          val prevRun = prevMap.optString(jobId, "")
          val lastStatus = job.optString("last_status", "")
          if (hasBaseline && prevRun.isNotEmpty() && prevRun != lastRun && lastStatus == "error") {
            val name = job.optString("name", "Cron Job").trim()
            val err = job.optString("last_error", "Scheduled job failed").trim()
            postHermesNotification(
                context = context,
                sessionId = "",
                title = "Hermes Cron Failed: $name",
                body = err.ifEmpty { "Scheduled run returned an error" },
                notifTag = "hermes_job_err_${jobId}_$lastRun",
            )
          }
        }
        prefs.edit().putString(KEY_HERMES_JOB_RUNS, nextMap.toString()).apply()
      }
    } catch (e: Exception) {
      Log.w(TAG, "Hermes jobs sync error: ${e.message}")
    }
  }

  private fun fetchHermesLastReply(baseUrl: String, apiKey: String, sessionId: String): String? {
    return try {
      val body = httpGetJson("$baseUrl/api/sessions/$sessionId/messages", apiKey) ?: return null
      val data = JSONObject(body).optJSONArray("data") ?: return null
      var lastAssistant: String? = null
      for (i in 0 until data.length()) {
        val msg = data.optJSONObject(i) ?: continue
        if (msg.optString("role") == "assistant") {
          val content = msg.optString("content", "").trim()
          if (content.isNotEmpty()) {
            lastAssistant = content.replace(Regex("\\s+"), " ")
          }
        }
      }
      lastAssistant
    } catch (_: Exception) {
      null
    }
  }

  private fun httpGetJson(urlString: String, token: String?): String? {
    val conn =
        try {
          (URL(urlString).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 8000
            readTimeout = 8000
            if (!token.isNullOrEmpty()) {
              setRequestProperty("Authorization", "Bearer $token")
            }
          }
        } catch (_: IOException) {
          return null
        }
    return try {
      if (conn.responseCode in 200..299) {
        BufferedReader(InputStreamReader(conn.inputStream)).use { it.readText() }
      } else {
        try {
          conn.errorStream?.use { it.readBytes() }
        } catch (_: Exception) {}
        null
      }
    } catch (_: IOException) {
      null
    } finally {
      conn.disconnect()
    }
  }

  private fun canPostNotifications(context: Context): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
    return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
        PackageManager.PERMISSION_GRANTED
  }

  private fun ensureChannels(context: Context) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
    val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (nm.getNotificationChannel(CHANNEL_EVENTS) == null) {
      nm.createNotificationChannel(
          NotificationChannel(
                  CHANNEL_EVENTS,
                  "Calendar Events",
                  NotificationManager.IMPORTANCE_HIGH,
              )
              .apply { description = "Upcoming 30-min reminders and event ended alerts" },
      )
    }
    if (nm.getNotificationChannel(CHANNEL_MAIL) == null) {
      nm.createNotificationChannel(
          NotificationChannel(
                  CHANNEL_MAIL,
                  "New Emails",
                  NotificationManager.IMPORTANCE_HIGH,
              )
              .apply { description = "Alerts when new inbox messages arrive" },
      )
    }
    if (nm.getNotificationChannel(CHANNEL_BLOGS) == null) {
      nm.createNotificationChannel(
          NotificationChannel(
                  CHANNEL_BLOGS,
                  "New Blog Posts",
                  NotificationManager.IMPORTANCE_HIGH,
              )
              .apply { description = "Alerts when new articles appear on rexonspace.in/blogs" },
      )
    }
    if (nm.getNotificationChannel(CHANNEL_HERMES) == null) {
      nm.createNotificationChannel(
          NotificationChannel(
                  CHANNEL_HERMES,
                  "Hermes Agent",
                  NotificationManager.IMPORTANCE_HIGH,
              )
              .apply { description = "Hermes replies and scheduled cron notifications" },
      )
    }
  }

  private fun postNotification(
      context: Context,
      channelId: String,
      notifId: Int,
      title: String,
      body: String,
      contentIntent: Intent?,
      fallbackIntent: Intent? = null,
  ) {
    if (!canPostNotifications(context)) return
    val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    val resolvedIntent =
        if (contentIntent != null &&
            contentIntent.resolveActivity(context.packageManager) != null) {
          contentIntent
        } else {
          fallbackIntent ?: appLaunchIntent(context)
        }

    val pendingIntent =
        resolvedIntent?.let {
          PendingIntent.getActivity(
              context,
              notifId,
              it,
              PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
          )
        }

    val builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          Notification.Builder(context, channelId)
        } else {
          @Suppress("DEPRECATION")
          Notification.Builder(context)
        }

    builder
        .setSmallIcon(R.mipmap.ic_launcher)
        .setContentTitle(title)
        .setContentText(body)
        .setStyle(Notification.BigTextStyle().bigText(body))
        .setAutoCancel(true)
        .setWhen(System.currentTimeMillis())

    if (pendingIntent != null) {
      builder.setContentIntent(pendingIntent)
    }

    nm.notify(notifId, builder.build())
  }

  private fun appLaunchIntent(context: Context): Intent? {
    val base = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
    return attachInternalToken(
        context,
        base.apply {
          addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        },
    )
  }

  private fun scheduleAlarm(context: Context, requestCode: Int, triggerAtMs: Long) {
    val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    val intent =
        Intent(context, SyncAlarmReceiver::class.java).apply {
          action = "in.rexonspace.rexon_home.ACTION_SYNC_NOW"
        }
    val pi =
        PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      if (am.canScheduleExactAlarms()) {
        try {
          am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
          return
        } catch (_: SecurityException) {}
      }
      am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
    } else {
      am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
    }
  }

  private fun cancelAlarms(context: Context) {
    val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    for (req in listOf(REQ_PERIODIC_SYNC, REQ_EVENT_WAKE)) {
      val intent =
          Intent(context, SyncAlarmReceiver::class.java).apply {
            action = "in.rexonspace.rexon_home.ACTION_SYNC_NOW"
          }
      val pi =
          PendingIntent.getBroadcast(
              context,
              req,
              intent,
              PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
          )
      if (pi != null) {
        am.cancel(pi)
        pi.cancel()
      }
    }
  }

  private fun toRfc3339Local(ms: Long): String {
    val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US)
    return fmt.format(Date(ms))
  }

  private fun parseRfc3339Ms(value: String): Long? {
    val normalized = if (value.endsWith("Z")) "${value.dropLast(1)}+00:00" else value
    val patterns =
        listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss",
        )
    for (pattern in patterns) {
      try {
        val fmt = SimpleDateFormat(pattern, Locale.US).apply {
          timeZone = TimeZone.getDefault()
        }
        val d = fmt.parse(normalized)
        if (d != null) return d.time
      } catch (_: Exception) {}
    }
    return null
  }

  private fun formatHHmm(ms: Long): String {
    return SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(ms))
  }

  private fun decodeHtmlEntities(input: String): String {
    if (!input.contains("&")) return input
    var out =
        input
            .replace("&#39;", "'")
            .replace("&#x27;", "'")
            .replace("&apos;", "'")
            .replace("&quot;", "\"")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&nbsp;", " ")
    out =
        Regex("&#(\\d+);").replace(out) { m ->
          val code = m.groupValues[1].toIntOrNull()
          if (code != null) code.toChar().toString() else m.value
        }
    return out
  }
}

