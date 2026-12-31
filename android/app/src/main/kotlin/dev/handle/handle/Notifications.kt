package dev.handle.handle

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/** What the morning report and the reminders have in common. */
object Notifications {
    /** Whether Android would show one. */
    fun allowed(context: Context, channel: String): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val found = manager.getNotificationChannel(channel) ?: return true
        return found.importance != NotificationManager.IMPORTANCE_NONE
    }

    /** [extras] go to [MainActivity] on a tap. */
    fun show(
        context: Context, channel: String, id: Int, title: String, text: String?,
        extras: Intent.() -> Intent,
    ) {
        val open = PendingIntent.getActivity(
            context, id,
            Intent(context, MainActivity::class.java).extras()
                // Also closes an Android screen left open on top of Handle.
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = builder(context, channel)
            .setSmallIcon(if (id == Report.ID) R.drawable.ic_report else R.drawable.ic_reminder)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setAutoCancel(true)
        if (id != Report.ID) builder.setGroup(channel)
        context.getSystemService(NotificationManager::class.java).notify(id, builder.build())
    }

    /**
     * Holds a channel's notifications together. Android's own bundle would open
     * Handle and clear them all on one tap. This has nothing to open, so that
     * its arrow or a tap can only unfold it. Call after each change.
     */
    fun bundle(context: Context, channel: String, id: Int) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val inside = manager.activeNotifications.filter { it.notification.group == channel && it.id != id }
        // Not while one is left: Android would clear that one with it.
        if (inside.isEmpty()) return manager.cancel(id)
        if (inside.size < 2) return
        manager.notify(
            id,
            builder(context, channel).setSmallIcon(R.drawable.ic_reminder)
                .setGroup(channel).setGroupSummary(true).setOnlyAlertOnce(true).build(),
        )
    }

    private fun builder(context: Context, channel: String) =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setDefaults(Notification.DEFAULT_ALL)
                .setPriority(Notification.PRIORITY_HIGH)
        }

    /** Wakes [AlarmReceiver] at [time]. One for each [code]. Null for never. */
    fun setAlarm(context: Context, code: Int, time: Long?) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val alarm = PendingIntent.getBroadcast(
            context, code, Intent(context, AlarmReceiver::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        when {
            time == null -> alarms.cancel(alarm)
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms() ->
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
            else -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
        }
    }
}

/** At a set time, and whenever Android has dropped or shifted the alarms. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Report.update(context)
        // Only Android's own messages have an action.
        Reminders.check(context, goAsync(), changed = intent.action != null)
    }
}
