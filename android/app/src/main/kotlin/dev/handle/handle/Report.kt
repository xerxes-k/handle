package dev.handle.handle

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * The daily notification that the morning report is ready. It says nothing
 * from the notes, and never reads them.
 */
object Report {
    const val TAPPED = "report"
    private const val CHANNEL = "report"
    const val ID = 1
    private const val DEFAULT = 7 * 60

    private fun prefs(context: Context) =
        context.getSharedPreferences("report", Context.MODE_PRIVATE)

    fun isOn(context: Context) = prefs(context).getBoolean("on", true)

    /** Minutes after midnight. */
    fun minutes(context: Context) = prefs(context).getInt("minutes", DEFAULT)

    /** Called each time Handle opens. The wording comes from lib/strings.dart. */
    fun start(context: Context, title: String, channel: String) {
        val prefs = prefs(context)
        prefs.edit().putString("title", title).putString("channel", channel).commit()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, channel, NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        if (!prefs.contains("last")) set(context, isOn(context), minutes(context))
        update(context)
    }

    fun set(context: Context, on: Boolean, minutes: Int) {
        val now = Calendar.getInstance()
        // A time that has passed today counts from tomorrow.
        val last = if (now.before(at(now, minutes))) "" else dateOf(now)
        prefs(context).edit()
            .putBoolean("on", on).putInt("minutes", minutes).putString("last", last).commit()
        update(context)
    }

    /**
     * Shows today's notification if it is time and it hasn't been shown, also
     * when the phone was off at the time. Then sets the alarm for the next one.
     */
    fun update(context: Context) {
        val prefs = prefs(context)
        // Not opened since it was installed.
        var last = prefs.getString("last", null) ?: return
        if (!isOn(context)) return Notifications.setAlarm(context, 0, null)
        val now = Calendar.getInstance()
        var next = at(now, minutes(context))
        val passed = !now.before(next)
        if (last > dateOf(now)) {
            // Back to an earlier date, by travel or a changed clock. That day has
            // had its report, unless its time is still to come.
            last = if (passed) dateOf(now) else ""
            prefs.edit().putString("last", last).commit()
        }
        if (passed) {
            if (last != dateOf(now)) {
                show(context)
                prefs.edit().putString("last", dateOf(now)).commit()
            }
            // From today, not from [next]: a clock change can have shifted that.
            next = at((now.clone() as Calendar).apply { add(Calendar.DATE, 1) }, minutes(context))
        }
        Notifications.setAlarm(context, 0, next.timeInMillis)
    }

    private fun at(day: Calendar, minutes: Int) = (day.clone() as Calendar).apply {
        set(Calendar.HOUR_OF_DAY, minutes / 60)
        set(Calendar.MINUTE, minutes % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }

    private fun dateOf(day: Calendar) = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(day.time)

    fun allowed(context: Context) = Notifications.allowed(context, CHANNEL)

    private fun show(context: Context) = Notifications.show(
        context, CHANNEL, ID, prefs(context).getString("title", "")!!, null,
    ) { putExtra(TAPPED, System.currentTimeMillis()) }
}
