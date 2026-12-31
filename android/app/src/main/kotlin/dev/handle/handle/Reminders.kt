package dev.handle.handle

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.text.ParseException
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Notifications for the reminders in the notes. lib/core/due_reminders.dart
 * decides which are due. This keeps its plan, wakes it up in time, also with
 * Handle closed, and shows what it says. Everything here runs on the main
 * thread.
 */
object Reminders {
    /** On a tapped notification: which reminder it was. */
    const val KEY = "reminder"
    private const val CHANNEL = "reminders"

    /** Of the notification that a reminder couldn't be checked. */
    private const val LOST = 2
    private const val BUNDLE = 3
    private const val FIRST_ID = 100

    /** Notes can change without Handle noticing, so look again this often. */
    private const val LOOK_AGAIN = 3 * 60 * 60 * 1000L

    private const val RETRY = 2 * 60 * 1000L
    private const val RETRY_FOR = 60 * 60 * 1000L

    /** Android allows a minute. Without "All files access" it takes about 10 seconds. */
    private const val MOST = 45_000L

    /** Goes up with each saved plan, so that one made from an older one is refused. */
    private var version = 0
    private var engine: FlutterEngine? = null
    private var again = false
    private val waiting = ArrayList<BroadcastReceiver.PendingResult>()

    private fun prefs(context: Context) =
        context.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    fun allowed(context: Context) = Notifications.allowed(context, CHANNEL)

    /** What both the open app and the background check need. */
    private fun answer(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // The wording comes from lib/strings.dart.
            "start" -> {
                val name = call.argument<String>("channel")!!
                prefs(context).edit()
                    .putString("channel", name)
                    .putString("lost", call.argument("lost")).commit()
                makeChannel(context, name)
                result.success(null)
            }
            "state" -> result.success(
                listOf(version, list(context, "shown"), list(context, "plan"), allowed(context)),
            )
            "save" -> result.success(save(context, call))
            else -> result.notImplemented()
        }
    }

    /** For the open app. [tapped] gives a tapped reminder, once. */
    fun connect(context: Context, messenger: BinaryMessenger, tapped: () -> String?) =
        MethodChannel(messenger, "handle/reminders").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "tapped") result.success(tapped())
                else answer(context, call, result)
            }
        }

    private fun makeChannel(context: Context, name: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_HIGH),
        )
    }

    /** Shows what is due and keeps the plan. False if the plan is an old one. */
    private fun save(context: Context, call: MethodCall): Boolean {
        if (call.argument<Int>("version") != version) return false
        version++
        val prefs = prefs(context)
        val show = call.argument<List<Map<String, String>>>("show")!!
        var id = prefs.getInt("id", FIRST_ID)
        // First, so that nothing is shown twice if Android stops Handle here.
        prefs.edit()
            .putInt("id", id + show.size)
            .putString("shown", JSONArray(call.argument<List<String>>("shown")!!).toString())
            .putString("plan", JSONArray(call.argument<List<String>>("plan")!!).toString())
            .commit()
        for (one in show) {
            Notifications.show(context, CHANNEL, id, one["title"]!!, one["text"]) {
                // Below zero, to differ from the report's.
                putExtra(Report.TAPPED, -id.toLong()).putExtra(KEY, one["key"])
            }
            id++
        }
        if (call.argument<Boolean>("lost")!!) showLost(context)
        else if (show.isNotEmpty()) context.getSystemService(NotificationManager::class.java).cancel(LOST)
        bundle(context)
        setAlarm(context)
        return true
    }

    private fun showLost(context: Context) = Notifications.show(
        context, CHANNEL, LOST, prefs(context).getString("lost", "")!!, null,
    ) { this }

    fun bundle(context: Context) = Notifications.bundle(context, CHANNEL, BUNDLE)

    private fun list(context: Context, name: String): List<String> {
        val all = JSONArray(prefs(context).getString(name, "[]"))
        return List(all.length()) { all.getString(it) }
    }

    /** The local time that a reminder starts with, in this time zone. */
    private fun timeOf(key: String): Long? = try {
        SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).parse(key)?.time
    } catch (e: ParseException) {
        null
    }

    /**
     * Sets the alarm for the next one. While a check runs, those that are due
     * are still in the plan: with [retry] it tries again soon, in case Android
     * stops Handle before the end. Without it, one whose time came just now is
     * due at once.
     */
    private fun setAlarm(context: Context, retry: Boolean = false) {
        val now = System.currentTimeMillis()
        val times = list(context, "plan").mapNotNull(::timeOf)
        val next = times.mapNotNull {
            if (it > now || !retry) it else if (now - it < RETRY_FOR) now + RETRY else null
        }.minOrNull()
        Notifications.setAlarm(
            context, 1, if (times.isEmpty()) null else minOf(next ?: Long.MAX_VALUE, now + LOOK_AGAIN),
        )
    }

    /**
     * Reads the notes again in the background, and shows what is due.
     * [changed] if only the clock changed or the phone started.
     */
    fun check(context: Context, pending: BroadcastReceiver.PendingResult, changed: Boolean) {
        if (changed && list(context, "plan").isEmpty()) return pending.finish()
        waiting.add(pending)
        setAlarm(context, retry = true)
        if (engine != null) again = true else run(context.applicationContext)
    }

    private fun run(context: Context) {
        again = false
        val workers = Executors.newFixedThreadPool(16)
        val main = Handler(Looper.getMainLooper())
        var over = false
        fun end(fine: Boolean) {
            if (over) return
            over = true
            main.removeCallbacksAndMessages(null)
            // Not from inside its own message.
            main.post {
                engine?.destroy()
                engine = null
                workers.shutdown()
                if (!fine) failed(context)
                // Android wouldn't wait for a second slow one.
                if (again && fine) return@post run(context)
                waiting.forEach { it.finish() }
                waiting.clear()
            }
        }
        main.postDelayed({ end(false) }, MOST)
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val started = FlutterEngine(context, null, false)
            engine = started
            val messenger = started.dartExecutor.binaryMessenger
            MethodChannel(messenger, "handle/reminders").setMethodCallHandler { call, result ->
                if (call.method == "done") {
                    result.success(null)
                    end(call.arguments as Boolean)
                } else {
                    answer(context, call, result)
                }
            }
            notes(context, messenger, workers, main)
            started.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "checkReminders"),
            )
        } catch (e: Exception) {
            Log.w("Handle", "Reminder check failed", e)
            end(false)
        }
    }

    /** Only reading: a background check can't change a note. */
    private fun notes(
        context: Context, messenger: BinaryMessenger, workers: ExecutorService, main: Handler,
    ) {
        var reader: DirectReader? = null
        MethodChannel(messenger, "handle/vault").setMethodCallHandler { call, result ->
            if (call.method == "folder") {
                val folder = context.getSharedPreferences("vault", Context.MODE_PRIVATE)
                    .getString("folder", null)
                return@setMethodCallHandler result.success(folder?.let { listOf(it, "") })
            }
            if (call.method != "list" && call.method != "peek") {
                return@setMethodCallHandler result.notImplemented()
            }
            val folder = Uri.parse(call.argument<String>("folder")!!)
            // Doesn't watch, which would end the open app's watching.
            if (call.method == "list") reader = DirectReader.of(context, folder, null)
            val vault = Vault(context.contentResolver, folder, reader)
            workers.execute {
                val reply: () -> Unit = try {
                    val value: Any = if (call.method == "list") vault.list() else vault.peek(call.argument("path")!!);
                    { result.success(value) }
                } catch (e: VaultException) {
                    { result.error(e.code, e.message, null) }
                } catch (e: Exception) {
                    { result.error("failed", e.javaClass.simpleName, null) }
                }
                // Dropped if the check has ended meanwhile.
                main.post { if (engine != null) reply() }
            }
        }
    }

    /**
     * The notes couldn't be read. Says so if a reminder was due, because it may
     * still hold. It isn't noted as shown, so it comes when Handle is opened.
     */
    private fun failed(context: Context) {
        val now = System.currentTimeMillis()
        val (due, plan) = list(context, "plan").partition { (timeOf(it) ?: 0) <= now }
        if (due.isEmpty()) return
        version++
        prefs(context).edit().putString("plan", JSONArray(plan).toString()).commit()
        showLost(context)
        setAlarm(context)
    }
}
