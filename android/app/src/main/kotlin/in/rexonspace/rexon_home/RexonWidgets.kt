package `in`.rexonspace.rexon_home

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class WeatherWidgetProvider : AppWidgetProvider() {
  override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
    RexonWidgets.updateWeatherWidgets(context, appWidgetManager, appWidgetIds)
    RexonWidgets.refreshKindAsync(context, "weather")
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    RexonWidgets.updateWeatherWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
  }

  override fun onReceive(context: Context, intent: Intent) {
    super.onReceive(context, intent)
    if (intent.action == RexonWidgets.ACTION_WIDGET_REFRESH) {
      RexonWidgets.refreshKindAsync(context, "weather")
    }
  }
}

class StatusWidgetProvider : AppWidgetProvider() {
  override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
    RexonWidgets.updateStatusWidgets(context, appWidgetManager, appWidgetIds)
    RexonWidgets.refreshKindAsync(context, "status")
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    RexonWidgets.updateStatusWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
  }

  override fun onReceive(context: Context, intent: Intent) {
    super.onReceive(context, intent)
    if (intent.action == RexonWidgets.ACTION_WIDGET_REFRESH) {
      RexonWidgets.refreshKindAsync(context, "status")
    }
  }
}

class HermesWidgetProvider : AppWidgetProvider() {
  override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
    RexonWidgets.updateHermesWidgets(context, appWidgetManager, appWidgetIds)
    RexonWidgets.refreshKindAsync(context, "hermes")
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    RexonWidgets.updateHermesWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
  }

  override fun onReceive(context: Context, intent: Intent) {
    super.onReceive(context, intent)
    if (intent.action == RexonWidgets.ACTION_WIDGET_REFRESH) {
      RexonWidgets.refreshKindAsync(context, "hermes")
    }
  }
}

class CalendarWidgetProvider : AppWidgetProvider() {
  override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
    RexonWidgets.updateCalendarWidgets(context, appWidgetManager, appWidgetIds)
    RexonWidgets.refreshKindAsync(context, "calendar")
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    RexonWidgets.updateCalendarWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
  }

  override fun onReceive(context: Context, intent: Intent) {
    super.onReceive(context, intent)
    if (intent.action == RexonWidgets.ACTION_WIDGET_REFRESH) {
      RexonWidgets.refreshKindAsync(context, "calendar")
    }
  }
}

object RexonWidgets {
  const val ACTION_WIDGET_REFRESH = "in.rexonspace.rexon_home.ACTION_WIDGET_REFRESH"

  private const val PREFS_WIDGETS = "rexon_home_widgets"
  private const val KEY_WEATHER_JSON = "weather_json"
  private const val KEY_STATUS_JSON = "status_json"
  private const val KEY_HERMES_JSON = "hermes_json"
  private const val KEY_CALENDAR_JSON = "calendar_json"
  private const val KEY_STATUS_URL = "status_base_url"
  private const val KEY_WEATHER_CITY = "weather_city"
  private const val KEY_WEATHER_LAT = "weather_lat"
  private const val KEY_WEATHER_LON = "weather_lon"

  private const val DEFAULT_STATUS_URL = "https://apistatus.rexonspace.in"
  private const val DEFAULT_CITY = "Silukuvarpatty"
  private const val DEFAULT_LAT = 10.155028
  private const val DEFAULT_LON = 77.883111

  private val executor = Executors.newSingleThreadExecutor()

  private enum class WidgetSize { COMPACT, SQUARE, MEDIUM, LARGE }

  // ---------------------------------------------------------------------------
  // Store updates (from Flutter or native background sync)
  // ---------------------------------------------------------------------------

  fun saveWeatherJson(context: Context, json: String, lat: Double?, lon: Double?, city: String?) {
    val prefs = context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
    prefs.edit().apply {
      putString(KEY_WEATHER_JSON, json)
      if (lat != null && lon != null) {
        putFloat(KEY_WEATHER_LAT, lat.toFloat())
        putFloat(KEY_WEATHER_LON, lon.toFloat())
      }
      if (!city.isNullOrEmpty()) {
        putString(KEY_WEATHER_CITY, city)
      }
      apply()
    }
    updateWeatherWidgets(context)
  }

  fun saveStatusJson(context: Context, json: String) {
    context
        .getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
        .edit()
        .putString(KEY_STATUS_JSON, json)
        .apply()
    updateStatusWidgets(context)
  }

  fun saveHermesJson(context: Context, json: String) {
    context
        .getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
        .edit()
        .putString(KEY_HERMES_JSON, json)
        .apply()
    updateHermesWidgets(context)
  }

  fun saveCalendarJson(context: Context, json: String, updateWidgets: Boolean = true) {
    context
        .getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
        .edit()
        .putString(KEY_CALENDAR_JSON, json)
        .apply()
    if (updateWidgets) {
      updateCalendarWidgets(context)
    }
  }

  fun configureStatusUrl(context: Context, statusUrl: String) {
    context
        .getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
        .edit()
        .putString(
            KEY_STATUS_URL,
            statusUrl.trim().trimEnd('/').ifEmpty { DEFAULT_STATUS_URL },
        )
        .apply()
  }

  fun updateAllWidgets(context: Context) {
    updateWeatherWidgets(context)
    updateStatusWidgets(context)
    updateHermesWidgets(context)
    updateCalendarWidgets(context)
  }

  // ---------------------------------------------------------------------------
  // Background Refresh
  // ---------------------------------------------------------------------------

  fun refreshKindAsync(context: Context, kind: String) {
    val appCtx = context.applicationContext
    executor.execute {
      try {
        when (kind) {
          "weather" -> {
            fetchWeatherToStore(appCtx)
            updateWeatherWidgets(appCtx)
          }
          "status" -> {
            fetchStatusToStore(appCtx)
            updateStatusWidgets(appCtx)
          }
          "hermes", "calendar" -> {
            HomeBackgroundSync.runSyncNow(appCtx)
          }
        }
      } catch (_: Exception) {}
    }
  }

  fun fetchWeatherToStore(context: Context) {
    val prefs = context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
    val city = prefs.getString(KEY_WEATHER_CITY, DEFAULT_CITY) ?: DEFAULT_CITY
    val lat = prefs.getFloat(KEY_WEATHER_LAT, DEFAULT_LAT.toFloat()).toDouble()
    val lon = prefs.getFloat(KEY_WEATHER_LON, DEFAULT_LON.toFloat()).toDouble()

    val url =
        "https://api.open-meteo.com/v1/forecast" +
            "?latitude=$lat&longitude=$lon" +
            "&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,uv_index,is_day" +
            "&hourly=temperature_2m,weather_code,wind_speed_10m,is_day,precipitation_probability" +
            "&forecast_days=2&timezone=auto"
    val body = httpGet(url, null) ?: return
    val root = JSONObject(body)
    val cur = root.optJSONObject("current") ?: return
    val hourly = root.optJSONObject("hourly")

    val now = System.currentTimeMillis()
    val hourFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm", Locale.US)
    val dispFmt = SimpleDateFormat("HH:mm", Locale.US)
    val dayFmt = SimpleDateFormat("dd/MM", Locale.US)
    val curHourPrefix = hourFmt.format(Date(now)).substring(0, 13)

    val outHourly = JSONArray()
    if (hourly != null) {
      val times = hourly.optJSONArray("time") ?: JSONArray()
      val temps = hourly.optJSONArray("temperature_2m") ?: JSONArray()
      val codes = hourly.optJSONArray("weather_code") ?: JSONArray()
      val winds = hourly.optJSONArray("wind_speed_10m") ?: JSONArray()
      val days = hourly.optJSONArray("is_day") ?: JSONArray()
      val rains = hourly.optJSONArray("precipitation_probability") ?: JSONArray()

      var started = false
      for (i in 0 until times.length()) {
        val rawT = times.optString(i, "")
        if (rawT.isEmpty()) continue
        if (!started && rawT.startsWith(curHourPrefix)) {
          started = true
        }
        if (!started) continue
        val d =
            try {
              hourFmt.parse(rawT)
            } catch (_: Exception) {
              null
            }
        val label =
            when {
              outHourly.length() == 0 -> "Now"
              rawT.endsWith("T00:00") && d != null -> dayFmt.format(d)
              d != null -> dispFmt.format(d)
              else -> rawT.takeLast(5)
            }
        outHourly.put(
            JSONObject().apply {
              put("label", label)
              put("temp", temps.optDouble(i, 0.0))
              put("code", codes.optInt(i, 0))
              put("isDay", days.optInt(i, 1) == 1)
              put("wind", winds.optDouble(i, 0.0))
              put("rain", rains.optInt(i, 0))
            })
        if (outHourly.length() >= 8) break
      }
    }

    val payload =
        JSONObject().apply {
          put("city", city)
          put("temp", cur.optDouble("temperature_2m", 0.0))
          put("humidity", cur.optInt("relative_humidity_2m", 0))
          put("wind", cur.optDouble("wind_speed_10m", 0.0))
          put("uv", cur.optDouble("uv_index", 0.0))
          put("code", cur.optInt("weather_code", 0))
          put("isDay", cur.optInt("is_day", 1) == 1)
          put("hourly", outHourly)
          put("updatedAt", dispFmt.format(Date(now)))
        }
    prefs.edit().putString(KEY_WEATHER_JSON, payload.toString()).apply()
  }

  fun fetchStatusToStore(context: Context) {
    val prefs = context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
    val baseUrl =
        (prefs.getString(KEY_STATUS_URL, DEFAULT_STATUS_URL) ?: DEFAULT_STATUS_URL).trimEnd('/')
    val nowLabel = SimpleDateFormat("HH:mm", Locale.US).format(Date())

    val body = httpGet("$baseUrl/", null)
    if (body == null) {
      val downObj =
          JSONObject().apply {
            put("online", false)
            put("available", 0)
            put("total", 0)
            put("label", "Server Down")
            put("cpuPercent", "--")
            put("ramPercent", "--")
            put("diskPercent", "--")
            put("cpuTemp", "--")
            put("services", JSONArray())
            put("updatedAt", nowLabel)
          }
      prefs.edit().putString(KEY_STATUS_JSON, downObj.toString()).apply()
      return
    }

    val root = JSONObject(body)
    val servicesObj = root.optJSONObject("services")
    var avail = 0
    var total = 0
    val svcList = JSONArray()
    if (servicesObj != null) {
      val keys = servicesObj.keys()
      while (keys.hasNext()) {
        val k = keys.next()
        val item = servicesObj.optJSONObject(k) ?: continue
        total++
        val status = item.optString("status", "")
        val running = item.optBoolean("running", status == "available")
        val ok = status == "available" || running
        if (ok) avail++
        svcList.put(
            JSONObject().apply {
              put("name", k)
              put("ok", ok)
            })
      }
    }

    val sys = root.optJSONObject("system")
    val cpuRaw = sys?.optString("cpu_usage", "--")?.replace("%", "")?.trim() ?: "--"
    val ramObj = sys?.optJSONObject("ram")
    val ramPct =
        if (ramObj != null) {
          val used = ramObj.optDouble("used_bytes", 0.0)
          val tot = ramObj.optDouble("total_bytes", 0.0)
          if (tot > 0) "${((used / tot) * 100.0).roundToInt()}%" else "--"
        } else {
          "--"
        }
    val diskObj = sys?.optJSONObject("disk")
    val diskPct =
        if (diskObj != null) "${diskObj.optDouble("used_percent", 0.0).roundToInt()}%" else "--"

    val temps = sys?.optJSONObject("temperatures")
    val cpuTemp = temps?.optString("cpu", "--")?.trim()?.ifEmpty { "--" } ?: "--"

    val label =
        when {
          total > 0 && avail == total -> "All Systems Operational"
          avail > 0 -> "Partial Outage"
          else -> "Systems Down"
        }

    val out =
        JSONObject().apply {
          put("online", total == 0 || avail > 0)
          put("available", avail)
          put("total", total)
          put("label", label)
          put("cpuPercent", if (cpuRaw == "--") "--" else "$cpuRaw%")
          put("ramPercent", ramPct)
          put("diskPercent", diskPct)
          put("cpuTemp", cpuTemp)
          put("services", svcList)
          put("updatedAt", nowLabel)
        }
    prefs.edit().putString(KEY_STATUS_JSON, out.toString()).apply()
  }

  // ---------------------------------------------------------------------------
  // Renderers with Responsive Size Support
  // ---------------------------------------------------------------------------

  fun updateWeatherWidgets(
      context: Context,
      manager: AppWidgetManager = AppWidgetManager.getInstance(context),
      ids: IntArray? = null,
  ) {
    val widgetIds =
        ids ?: manager.getAppWidgetIds(ComponentName(context, WeatherWidgetProvider::class.java))
    if (widgetIds.isEmpty()) return
    val json =
        context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
            .getString(KEY_WEATHER_JSON, null)
    val data = parseObj(json)

    val curveCache = HashMap<Int, Bitmap>()
    for (id in widgetIds) {
      val rv =
          buildResponsive(context, manager, id) { size ->
            buildWeatherView(context, size, data, curveCache)
          }
      manager.updateAppWidget(id, rv)
    }
  }

  fun updateStatusWidgets(
      context: Context,
      manager: AppWidgetManager = AppWidgetManager.getInstance(context),
      ids: IntArray? = null,
  ) {
    val widgetIds =
        ids ?: manager.getAppWidgetIds(ComponentName(context, StatusWidgetProvider::class.java))
    if (widgetIds.isEmpty()) return
    val json =
        context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
            .getString(KEY_STATUS_JSON, null)
    val data = parseObj(json)

    for (id in widgetIds) {
      val rv = buildResponsive(context, manager, id) { size -> buildStatusView(context, size, data) }
      manager.updateAppWidget(id, rv)
    }
  }

  fun updateHermesWidgets(
      context: Context,
      manager: AppWidgetManager = AppWidgetManager.getInstance(context),
      ids: IntArray? = null,
  ) {
    val widgetIds =
        ids ?: manager.getAppWidgetIds(ComponentName(context, HermesWidgetProvider::class.java))
    if (widgetIds.isEmpty()) return
    val json =
        context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
            .getString(KEY_HERMES_JSON, null)
    val data = parseObj(json)

    for (id in widgetIds) {
      val rv = buildResponsive(context, manager, id) { size -> buildHermesView(context, size, data) }
      manager.updateAppWidget(id, rv)
    }
  }

  fun updateCalendarWidgets(
      context: Context,
      manager: AppWidgetManager = AppWidgetManager.getInstance(context),
      ids: IntArray? = null,
  ) {
    val widgetIds =
        ids ?: manager.getAppWidgetIds(ComponentName(context, CalendarWidgetProvider::class.java))
    if (widgetIds.isEmpty()) return
    val json =
        context.getSharedPreferences(PREFS_WIDGETS, Context.MODE_PRIVATE)
            .getString(KEY_CALENDAR_JSON, null)
    val data = parseObj(json)

    for (id in widgetIds) {
      val rv = buildResponsive(context, manager, id) { size -> buildCalendarView(context, size, data) }
      manager.updateAppWidget(id, rv)
    }
  }

  private fun buildResponsive(
      context: Context,
      manager: AppWidgetManager,
      widgetId: Int,
      factory: (WidgetSize) -> RemoteViews,
  ): RemoteViews {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      val sizesMap =
          mapOf(
              SizeF(110f, 40f) to factory(WidgetSize.COMPACT),
              SizeF(110f, 110f) to factory(WidgetSize.SQUARE),
              SizeF(230f, 100f) to factory(WidgetSize.MEDIUM),
              SizeF(230f, 200f) to factory(WidgetSize.LARGE),
          )
      return RemoteViews(sizesMap)
    }
    val opts = manager.getAppWidgetOptions(widgetId)
    val minW = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
    val minH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
    val size =
        when {
          minH <= 85 -> WidgetSize.COMPACT
          minW < 200 -> WidgetSize.SQUARE
          minH >= 190 -> WidgetSize.LARGE
          else -> WidgetSize.MEDIUM
        }
    return factory(size)
  }

  // ---------------------------------------------------------------------------
  // Per-widget RemoteViews Builders
  // ---------------------------------------------------------------------------

  private fun buildWeatherView(
      context: Context,
      size: WidgetSize,
      data: JSONObject?,
      curveCache: MutableMap<Int, Bitmap>? = null,
  ): RemoteViews {
    val layoutId =
        when (size) {
          WidgetSize.COMPACT -> R.layout.widget_weather_compact
          WidgetSize.SQUARE -> R.layout.widget_weather_square
          WidgetSize.MEDIUM -> R.layout.widget_weather_medium
          WidgetSize.LARGE -> R.layout.widget_weather_large
        }
    val rv = RemoteViews(context.packageName, layoutId)
    val tempVal = data?.optDouble("temp", Double.NaN) ?: Double.NaN
    val tempStr = if (tempVal.isNaN()) "--°C" else "${tempVal.roundToInt()}°C"
    val city = data?.optString("city", DEFAULT_CITY)?.split(",")?.firstOrNull() ?: DEFAULT_CITY
    val code = data?.optInt("code", 0) ?: 0
    val isDay = data?.optBoolean("isDay", true) ?: true
    val cond = describeWeatherCode(code, isDay)
    val hum = data?.optInt("humidity", 0) ?: 0
    val wind = data?.optDouble("wind", 0.0) ?: 0.0
    val uv = data?.optDouble("uv", 0.0) ?: 0.0

    val uvLabel =
        when {
          tempVal.isNaN() -> "--"
          uv < 3 -> "${String.format(Locale.US, "%.1f", uv)} Low"
          uv < 6 -> "${String.format(Locale.US, "%.1f", uv)} Mod"
          uv < 8 -> "${String.format(Locale.US, "%.1f", uv)} High"
          else -> "${String.format(Locale.US, "%.1f", uv)} Ext"
        }
    val uvShort = if (tempVal.isNaN()) "--" else String.format(Locale.US, "%.1f", uv)
    val uvColorRes =
        when {
          tempVal.isNaN() -> R.color.w_text_muted
          uv < 3 -> R.color.w_badge_green_fg
          uv < 8 -> R.color.w_badge_amber_fg
          else -> R.color.w_badge_red_fg
        }
    val uvBadgeBg =
        when {
          tempVal.isNaN() -> R.drawable.widget_pill_neutral
          uv < 3 -> R.drawable.widget_badge_green
          uv < 8 -> R.drawable.widget_badge_amber
          else -> R.drawable.widget_badge_red
        }

    rv.setTextViewText(R.id.w_temp, tempStr)
    rv.setTextViewText(R.id.w_cond, if (size == WidgetSize.COMPACT) "$cond • UV $uvShort" else cond)
    rv.setTextViewText(
        R.id.w_city,
        if (size == WidgetSize.MEDIUM && !tempVal.isNaN()) "$city • $hum% RH • ${wind.roundToInt()} km/h"
        else city,
    )
    rv.setImageViewResource(R.id.w_icon, weatherIconRes(code, isDay))
    if (size == WidgetSize.MEDIUM || size == WidgetSize.LARGE) {
      rv.setTextViewText(R.id.w_uv_badge, "UV $uvShort")
      rv.setInt(R.id.w_uv_badge, "setBackgroundResource", uvBadgeBg)
      setThemeTextColor(rv, R.id.w_uv_badge, context, uvColorRes)
    }

    rv.setTextViewText(
        R.id.w_metrics,
        when {
          tempVal.isNaN() -> "Tap to load forecast"
          size == WidgetSize.SQUARE -> "$hum% RH • ${wind.roundToInt()} km/h • UV $uvShort"
          else -> "Humidity $hum%  •  Wind ${wind.roundToInt()} km/h  •  UV $uvLabel"
        },
    )

    val hourly = data?.optJSONArray("hourly") ?: JSONArray()
    val slotIds =
        listOf(
            Quad(R.id.w_h0_time, R.id.w_h0_temp, R.id.w_h0_icon, R.id.w_h0_wind),
            Quad(R.id.w_h1_time, R.id.w_h1_temp, R.id.w_h1_icon, R.id.w_h1_wind),
            Quad(R.id.w_h2_time, R.id.w_h2_temp, R.id.w_h2_icon, R.id.w_h2_wind),
            Quad(R.id.w_h3_time, R.id.w_h3_temp, R.id.w_h3_icon, R.id.w_h3_wind),
            Quad(R.id.w_h4_time, R.id.w_h4_temp, R.id.w_h4_icon, R.id.w_h4_wind),
        )
    val curveTemps = mutableListOf<Double>()
    val maxSlots = if (size == WidgetSize.LARGE) 5 else 4
    for (i in 0 until maxSlots) {
      val item = hourly.optJSONObject(i)
      val ids = slotIds[i]
      if (item != null) {
        val hTemp = item.optDouble("temp", 0.0)
        curveTemps.add(hTemp)
        rv.setTextViewText(ids.a, item.optString("label", "--"))
        rv.setTextViewText(ids.b, "${hTemp.roundToInt()}°")
        rv.setImageViewResource(
            ids.c,
            weatherIconRes(item.optInt("code", 0), item.optBoolean("isDay", true)),
        )
        val hw = item.optDouble("wind", 0.0)
        rv.setTextViewText(ids.d, "${hw.roundToInt()}km/h")
      } else {
        rv.setTextViewText(ids.a, "--")
        rv.setTextViewText(ids.b, "--°")
        rv.setTextViewText(ids.d, "")
      }
    }

    if ((size == WidgetSize.MEDIUM || size == WidgetSize.LARGE) && curveTemps.size >= 2) {
      val bmp =
          curveCache?.getOrPut(curveTemps.size) { renderTempCurveBitmap(curveTemps) }
              ?: renderTempCurveBitmap(curveTemps)
      rv.setImageViewBitmap(R.id.w_curve_img, bmp)
    }

    val updated = data?.optString("updatedAt", "") ?: ""
    rv.setTextViewText(
        R.id.w_footer,
        if (updated.isNotEmpty()) "Updated $updated • Tap for 48h forecast"
        else "Tap for 48h hourly forecast",
    )

    rv.setOnClickPendingIntent(
        R.id.w_root,
        launchRouteIntent(context, "weather", reqCode = 3010 + size.ordinal),
    )
    rv.setOnClickPendingIntent(
        R.id.w_refresh,
        refreshBroadcastIntent(context, WeatherWidgetProvider::class.java, 4010 + size.ordinal),
    )
    return rv
  }

  private fun buildStatusView(context: Context, size: WidgetSize, data: JSONObject?): RemoteViews {
    val layoutId =
        when (size) {
          WidgetSize.COMPACT -> R.layout.widget_status_compact
          WidgetSize.SQUARE -> R.layout.widget_status_square
          WidgetSize.MEDIUM -> R.layout.widget_status_medium
          WidgetSize.LARGE -> R.layout.widget_status_large
        }
    val rv = RemoteViews(context.packageName, layoutId)
    val avail = data?.optInt("available", 0) ?: 0
    val total = data?.optInt("total", 0) ?: 0
    val online = data?.optBoolean("online", false) ?: false
    val label = data?.optString("label", "Tap to check status") ?: "Tap to check status"
    val cpu = data?.optString("cpuPercent", "--") ?: "--"
    val ram = data?.optString("ramPercent", "--") ?: "--"
    val disk = data?.optString("diskPercent", "--") ?: "--"
    val temp = data?.optString("cpuTemp", "--") ?: "--"
    val updated = data?.optString("updatedAt", "") ?: ""

    val countBadge = if (total > 0) "$avail/$total up" else (if (online) "Online" else "Offline")
    val dotRes =
        when {
          data == null -> R.drawable.widget_dot_amber
          !online || (total > 0 && avail == 0) -> R.drawable.widget_dot_red
          total > 0 && avail < total -> R.drawable.widget_dot_amber
          else -> R.drawable.widget_dot_green
        }
    val badgeBg =
        when {
          data == null -> R.drawable.widget_badge_amber
          !online || (total > 0 && avail == 0) -> R.drawable.widget_badge_red
          total > 0 && avail < total -> R.drawable.widget_badge_amber
          else -> R.drawable.widget_badge_green
        }
    val badgeColorRes =
        when {
          data == null -> R.color.w_badge_amber_fg
          !online || (total > 0 && avail == 0) -> R.color.w_badge_red_fg
          total > 0 && avail < total -> R.color.w_badge_amber_fg
          else -> R.color.w_badge_green_fg
        }

    rv.setImageViewResource(R.id.s_dot, dotRes)
    rv.setTextViewText(
        R.id.s_headline,
        when (size) {
          WidgetSize.COMPACT -> "Rexon Server"
          else -> label
        },
    )
    rv.setTextViewText(
        R.id.s_subline,
        when (size) {
          WidgetSize.LARGE -> if (updated.isNotEmpty()) "Updated $updated" else "Tap for live telemetry"
          WidgetSize.MEDIUM -> if (updated.isNotEmpty()) "Updated $updated" else "Live telemetry"
          else -> "CPU $cpu • RAM $ram • $temp"
        },
    )
    rv.setTextViewText(R.id.s_badge, countBadge)
    setThemeTextColor(rv, R.id.s_badge, context, badgeColorRes)
    if (size == WidgetSize.MEDIUM || size == WidgetSize.LARGE) {
      rv.setInt(R.id.s_badge, "setBackgroundResource", badgeBg)
    }

    rv.setTextViewText(R.id.s_cpu, cpu)
    rv.setTextViewText(R.id.s_ram, ram)
    rv.setTextViewText(R.id.s_disk, disk)
    rv.setTextViewText(R.id.s_temp, temp)

    val tempVal = parseNumeric(temp)
    val tempColorRes =
        when {
          tempVal == null -> R.color.w_text_muted
          tempVal >= 75.0 -> R.color.w_badge_red_fg
          tempVal >= 60.0 -> R.color.w_badge_amber_fg
          else -> R.color.w_badge_green_fg
        }
    setThemeTextColor(rv, R.id.s_temp, context, tempColorRes)

    if (size == WidgetSize.MEDIUM || size == WidgetSize.LARGE) {
      rv.setProgressBar(R.id.s_cpu_bar, 100, parsePercentInt(cpu), false)
      rv.setProgressBar(R.id.s_ram_bar, 100, parsePercentInt(ram), false)
      rv.setProgressBar(R.id.s_disk_bar, 100, parsePercentInt(disk), false)
    }

    val services = data?.optJSONArray("services") ?: JSONArray()
    val svcRowIds = listOf(R.id.s_svc_row_0, R.id.s_svc_row_1, R.id.s_svc_row_2, R.id.s_svc_row_3)
    val svcDotIds = listOf(R.id.s_svc_dot_0, R.id.s_svc_dot_1, R.id.s_svc_dot_2, R.id.s_svc_dot_3)
    val svcIds = listOf(R.id.s_svc_0, R.id.s_svc_1, R.id.s_svc_2, R.id.s_svc_3)
    val svcStateIds = listOf(R.id.s_svc_state_0, R.id.s_svc_state_1, R.id.s_svc_state_2, R.id.s_svc_state_3)
    for (i in svcIds.indices) {
      val s = services.optJSONObject(i)
      if (s != null) {
        val ok = s.optBoolean("ok", false)
        rv.setViewVisibility(svcRowIds[i], View.VISIBLE)
        rv.setImageViewResource(
            svcDotIds[i],
            if (ok) R.drawable.widget_dot_green else R.drawable.widget_dot_red,
        )
        rv.setTextViewText(svcIds[i], s.optString("name", ""))
        rv.setTextViewText(svcStateIds[i], if (ok) "Online" else "Down")
        setThemeTextColor(
            rv,
            svcStateIds[i],
            context,
            if (ok) R.color.w_badge_green_fg else R.color.w_badge_red_fg,
        )
      } else {
        rv.setViewVisibility(svcRowIds[i], if (i == 0) View.VISIBLE else View.GONE)
        if (i == 0) {
          rv.setImageViewResource(svcDotIds[0], R.drawable.widget_dot_amber)
          rv.setTextViewText(svcIds[0], "No telemetry cached yet")
          rv.setTextViewText(svcStateIds[0], "")
        }
      }
    }

    rv.setOnClickPendingIntent(
        R.id.s_root,
        launchRouteIntent(context, "status", reqCode = 3020 + size.ordinal),
    )
    rv.setOnClickPendingIntent(
        R.id.s_refresh,
        refreshBroadcastIntent(context, StatusWidgetProvider::class.java, 4020 + size.ordinal),
    )
    return rv
  }

  private fun buildHermesView(context: Context, size: WidgetSize, data: JSONObject?): RemoteViews {
    val layoutId =
        when (size) {
          WidgetSize.COMPACT -> R.layout.widget_hermes_compact
          WidgetSize.SQUARE -> R.layout.widget_hermes_square
          WidgetSize.MEDIUM -> R.layout.widget_hermes_medium
          WidgetSize.LARGE -> R.layout.widget_hermes_large
        }
    val rv = RemoteViews(context.packageName, layoutId)
    val model = data?.optString("model", "hermes-agent")?.ifEmpty { "hermes-agent" } ?: "hermes-agent"
    val latestSid = data?.optString("latestSessionId", "") ?: ""
    val latestTitle = data?.optString("latestTitle", "Ask Hermes Agent") ?: "Ask Hermes Agent"
    val latestPreview =
        data?.optString("latestPreview", "Text, voice, image & files supported")
            ?: "Text, voice, image & files supported"

    rv.setTextViewText(R.id.h_subtitle, if (size == WidgetSize.COMPACT) model else "$model • Ready")
    rv.setTextViewText(R.id.h_latest_title, latestTitle)
    rv.setTextViewText(R.id.h_latest_preview, latestPreview)

    val sessions = data?.optJSONArray("sessions") ?: JSONArray()
    val rowBoxIds = listOf(R.id.h_row_0, R.id.h_row_1, R.id.h_row_2)
    val rowTitleIds = listOf(R.id.h_r0_title, R.id.h_r1_title, R.id.h_r2_title)
    val rowMetaIds = listOf(R.id.h_r0_meta, R.id.h_r1_meta, R.id.h_r2_meta)
    for (i in rowBoxIds.indices) {
      val s = sessions.optJSONObject(i)
      if (s != null) {
        val sid = s.optString("id", "")
        val isCron = s.optBoolean("isCron", false)
        val prefix = if (isCron) "Cron • " else ""
        rv.setViewVisibility(rowBoxIds[i], View.VISIBLE)
        rv.setTextViewText(rowTitleIds[i], "$prefix${s.optString("title", "Session")}")
        val preview = s.optString("preview", "")
        val timeLbl = s.optString("timeLabel", "")
        rv.setTextViewText(
            rowMetaIds[i],
            listOf(timeLbl, preview).filter { it.isNotEmpty() }.joinToString(" • "),
        )
        rv.setOnClickPendingIntent(
            rowBoxIds[i],
            launchRouteIntent(
                context,
                "hermes",
                sessionId = sid,
                reqCode = 3130 + size.ordinal * 10 + i,
            ),
        )
      } else {
        rv.setViewVisibility(rowBoxIds[i], if (i == 0) View.VISIBLE else View.GONE)
        if (i == 0) {
          rv.setTextViewText(rowTitleIds[0], "Start a new conversation")
          rv.setTextViewText(rowMetaIds[0], "Tap to chat with Hermes")
        }
      }
    }

    rv.setOnClickPendingIntent(
        R.id.h_root,
        launchRouteIntent(
            context,
            "hermes",
            sessionId = latestSid,
            reqCode = 3030 + size.ordinal,
        ),
    )
    rv.setOnClickPendingIntent(
        R.id.h_latest_card,
        launchRouteIntent(
            context,
            "hermes",
            sessionId = latestSid,
            reqCode = 3230 + size.ordinal,
        ),
    )
    rv.setOnClickPendingIntent(
        R.id.h_new_chat,
        launchRouteIntent(
            context,
            "hermes",
            newChat = true,
            reqCode = 3330 + size.ordinal,
        ),
    )
    rv.setOnClickPendingIntent(
        R.id.h_refresh,
        refreshBroadcastIntent(context, HermesWidgetProvider::class.java, 4030 + size.ordinal),
    )
    return rv
  }

  private fun buildCalendarView(context: Context, size: WidgetSize, data: JSONObject?): RemoteViews {
    val layoutId =
        when (size) {
          WidgetSize.COMPACT -> R.layout.widget_calendar_compact
          WidgetSize.SQUARE -> R.layout.widget_calendar_square
          WidgetSize.MEDIUM -> R.layout.widget_calendar_medium
          WidgetSize.LARGE -> R.layout.widget_calendar_large
        }
    val rv = RemoteViews(context.packageName, layoutId)
    val todayLabel = SimpleDateFormat("EEE, MMM d", Locale.US).format(Date())
    val events = data?.optJSONArray("events") ?: JSONArray()
    val total = data?.optInt("totalCount", events.length()) ?: events.length()
    val countSuffix = if (total == 1) "event" else "events"
    val nextTitle = data?.optString("nextTitle", "No events today") ?: "No events today"
    val nextMeta =
        data?.optString("nextMeta", "$todayLabel • $total $countSuffix")
            ?: "$todayLabel • $total $countSuffix"

    rv.setTextViewText(
        R.id.c_date,
        if (size == WidgetSize.MEDIUM) "Today • $todayLabel" else todayLabel,
    )
    rv.setTextViewText(
        R.id.c_count,
        if (size == WidgetSize.SQUARE) "$total" else "$total $countSuffix",
    )
    rv.setTextViewText(R.id.c_next_title, nextTitle)
    rv.setTextViewText(R.id.c_next_meta, nextMeta)
    rv.setTextViewText(
        R.id.c_footer,
        if (total == 0) "Free day • Tap for Brief" else "$total today • Tap to view",
    )

    val rowIds = listOf(R.id.c_row_0, R.id.c_row_1, R.id.c_row_2, R.id.c_row_3)
    val titleIds = listOf(R.id.c_e0_title, R.id.c_e1_title, R.id.c_e2_title, R.id.c_e3_title)
    val timeIds = listOf(R.id.c_e0_time, R.id.c_e1_time, R.id.c_e2_time, R.id.c_e3_time)
    val badgeIds = listOf(R.id.c_e0_badge, R.id.c_e1_badge, R.id.c_e2_badge, R.id.c_e3_badge)

    val maxRows = if (size == WidgetSize.LARGE) 4 else 2
    for (i in 0 until maxRows) {
      val ev = events.optJSONObject(i)
      if (ev != null) {
        val rawStatus = ev.optString("status", "UPCOMING").uppercase(Locale.US)
        val prettyStatus =
            when (rawStatus) {
              "ONGOING" -> "Ongoing"
              "UPCOMING" -> "Upcoming"
              "ALL DAY" -> "All day"
              else -> "Ended"
            }
        val statusColorRes =
            when (rawStatus) {
              "ONGOING" -> R.color.w_badge_green_fg
              "UPCOMING" -> R.color.w_badge_amber_fg
              else -> R.color.w_badge_neutral_fg
            }
        val statusBg =
            when (rawStatus) {
              "ONGOING" -> R.drawable.widget_badge_green
              "UPCOMING" -> R.drawable.widget_badge_amber
              else -> R.drawable.widget_badge_neutral
            }
        rv.setViewVisibility(rowIds[i], View.VISIBLE)
        rv.setTextViewText(titleIds[i], ev.optString("title", "(Untitled)"))
        rv.setTextViewText(timeIds[i], ev.optString("timeRange", ""))
        rv.setViewVisibility(badgeIds[i], View.VISIBLE)
        rv.setTextViewText(badgeIds[i], prettyStatus)
        rv.setInt(badgeIds[i], "setBackgroundResource", statusBg)
        setThemeTextColor(rv, badgeIds[i], context, statusColorRes)
      } else {
        rv.setViewVisibility(rowIds[i], if (i == 0) View.VISIBLE else View.GONE)
        if (i == 0) {
          rv.setTextViewText(titleIds[0], "No scheduled events today")
          rv.setTextViewText(timeIds[0], todayLabel)
          rv.setViewVisibility(badgeIds[0], View.GONE)
        }
      }
    }

    rv.setOnClickPendingIntent(
        R.id.c_root,
        launchRouteIntent(context, "home", reqCode = 3040 + size.ordinal),
    )
    rv.setOnClickPendingIntent(
        R.id.c_refresh,
        refreshBroadcastIntent(context, CalendarWidgetProvider::class.java, 4040 + size.ordinal),
    )
    return rv
  }

  // ---------------------------------------------------------------------------
  // Curve Bitmap & Helpers
  // ---------------------------------------------------------------------------

  private fun renderTempCurveBitmap(temps: List<Double>): Bitmap {
    val w = 480
    val h = 72
    val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)

    val minT = temps.minOrNull() ?: 0.0
    val maxT = temps.maxOrNull() ?: 0.0
    val span = max(4.0, maxT - minT)
    val mid = (minT + maxT) / 2.0

    val colW = w.toFloat() / temps.size.toFloat()
    val pts =
        temps.mapIndexed { i, t ->
          val norm = ((t - (mid - span / 2.0)) / span).coerceIn(0.0, 1.0)
          val x = (i + 0.5f) * colW
          val y = 14f + ((1.0 - norm) * 40.0).toFloat()
          Pair(x, y)
        }

    val curvePath = Path().apply { moveTo(pts.first().first, pts.first().second) }
    for (i in 0 until pts.size - 1) {
      val (x0, y0) = pts[i]
      val (x1, y1) = pts[i + 1]
      val cx = (x0 + x1) / 2f
      curvePath.cubicTo(cx, y0, cx, y1, x1, y1)
    }

    val fillPath =
        Path(curvePath).apply {
          lineTo(pts.last().first, h.toFloat())
          lineTo(pts.first().first, h.toFloat())
          close()
        }
    val fillPaint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
          shader =
              LinearGradient(
                  0f,
                  8f,
                  0f,
                  h.toFloat(),
                  Color.argb(56, 27, 110, 243),
                  Color.argb(0, 27, 110, 243),
                  Shader.TileMode.CLAMP,
              )
        }
    canvas.drawPath(fillPath, fillPaint)

    val strokePaint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
          color = Color.parseColor("#1B6EF3")
          style = Paint.Style.STROKE
          strokeWidth = 4.5f
          strokeCap = Paint.Cap.ROUND
        }
    canvas.drawPath(curvePath, strokePaint)

    // Highlighted dot on "Now"
    canvas.drawCircle(pts.first().first, pts.first().second, 9f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.argb(80, 27, 110, 243)
    })
    canvas.drawCircle(pts.first().first, pts.first().second, 5.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.parseColor("#1B6EF3")
    })
    canvas.drawCircle(pts.first().first, pts.first().second, 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.WHITE
    })

    return bmp
  }

  private fun setThemeTextColor(
      rv: RemoteViews,
      viewId: Int,
      context: Context,
      colorResId: Int,
  ) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      rv.setColor(viewId, "setTextColor", colorResId)
    } else {
      rv.setTextColor(viewId, ContextCompat.getColor(context, colorResId))
    }
  }

  private fun launchRouteIntent(
      context: Context,
      route: String,
      sessionId: String = "",
      newChat: Boolean = false,
      reqCode: Int,
  ): PendingIntent {
    val intent =
        HomeBackgroundSync.attachInternalToken(
            context,
            Intent(context, MainActivity::class.java).apply {
              flags =
                  Intent.FLAG_ACTIVITY_NEW_TASK or
                      Intent.FLAG_ACTIVITY_CLEAR_TOP or
                      Intent.FLAG_ACTIVITY_SINGLE_TOP
              putExtra("open_route", route)
              if (sessionId.isNotEmpty()) putExtra("hermes_session_id", sessionId)
              if (newChat) putExtra("hermes_new_chat", true)
            },
        )
    return PendingIntent.getActivity(
        context,
        reqCode,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
  }

  private fun refreshBroadcastIntent(context: Context, cls: Class<*>, reqCode: Int): PendingIntent {
    val intent = Intent(context, cls).apply { action = ACTION_WIDGET_REFRESH }
    return PendingIntent.getBroadcast(
        context,
        reqCode,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
  }

  private fun weatherIconRes(code: Int, isDay: Boolean): Int {
    if (code == 0) return if (isDay) R.drawable.ic_w_sun else R.drawable.ic_w_moon
    if ((code in 51..67) || (code in 80..82)) return R.drawable.ic_w_rain
    if (code >= 95) return R.drawable.ic_w_storm
    return R.drawable.ic_w_cloud
  }

  private fun describeWeatherCode(code: Int, isDay: Boolean): String {
    if (code == 0) return if (isDay) "Clear sky" else "Clear night"
    if (code <= 3) return "Partly cloudy"
    if (code == 45 || code == 48) return "Foggy"
    if ((code in 51..67) || (code in 80..82)) return "Rain"
    if (code >= 95) return "Storm"
    return "Cloudy"
  }

  private fun parseObj(raw: String?): JSONObject? {
    if (raw.isNullOrEmpty()) return null
    return try {
      JSONObject(raw)
    } catch (_: Exception) {
      null
    }
  }

  private fun httpGet(urlString: String, token: String?): String? {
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
        } catch (_: Exception) {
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
    } catch (_: Exception) {
      null
    } finally {
      conn.disconnect()
    }
  }

  private fun parseNumeric(raw: String): Double? {
    val match = Regex("[0-9]+(?:\\.[0-9]+)?").find(raw) ?: return null
    return match.value.toDoubleOrNull()
  }

  private fun parsePercentInt(raw: String): Int {
    val v = parseNumeric(raw) ?: return 0
    return v.roundToInt().coerceIn(0, 100)
  }

  private data class Quad(val a: Int, val b: Int, val c: Int, val d: Int)
}

