package dev.handle.handle

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.system.Os
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/** Connects lib/android_vault.dart to [Vault] and the system folder picker. */
class MainActivity : FlutterActivity() {
    private val workers = Executors.newFixedThreadPool(16)
    private var channel: MethodChannel? = null
    private var reports: MethodChannel? = null
    private var reminders: MethodChannel? = null
    private var asking: MethodChannel.Result? = null
    private var picking: MethodChannel.Result? = null
    private var saving: Pair<MethodChannel.Result, ByteArray>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "handle/vault")
        shown = this
        reports = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "handle/report")
        reminders = Reminders.connect(this, flutterEngine.dartExecutor.binaryMessenger) {
            intent?.getStringExtra(Reminders.KEY)?.takeIf { takeTap(intent) }
        }
        reports!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    Report.start(this, call.argument("title")!!, call.argument("channel")!!)
                    result.success(reportState())
                }
                "state" -> result.success(reportState())
                "set" -> {
                    Report.set(this, call.argument("on")!!, call.argument("minutes")!!)
                    result.success(reportState())
                }
                "ask" -> askToNotify(call.argument("first")!!, result)
                "tapped" -> result.success(
                    intent?.hasExtra(Reminders.KEY) != true && takeTap(intent),
                )
                else -> result.notImplemented()
            }
        }
        channel!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> pick(result)
                    "folder" -> result.success(savedFolder()?.let(::describe))
                    // Never copied off the phone by Android's own backup.
                    "backupDir" -> result.success("$noBackupFilesDir/notes")
                    "list" -> work(call, result) { it.list() }
                    "peek" -> work(call, result) { it.peek(call.argument("path")!!) }
                    "allFiles" -> result.success(DirectReader.allowed())
                    "allowAllFiles" -> allowAllFiles(result)
                    "read" -> work(call, result) { it.read(call.argument("path")!!) }
                    "write" -> work(call, result) {
                        it.write(
                            call.argument("path")!!,
                            call.argument("expected")!!,
                            call.argument("bytes")!!,
                        )
                        null // Flutter cannot receive Unit.
                    }
                    "create" -> work(call, result) {
                        it.create(call.argument("path")!!)
                        null
                    }
                    "open" -> openInObsidian(call, result)
                    "saveCopy" -> saveCopy(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun reportState(): List<Any> = listOf(
        Report.isOn(this),
        Report.minutes(this),
        Report.allowed(this),
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            getSystemService(ActivityManager::class.java).isBackgroundRestricted,
        Build.MANUFACTURER.equals("samsung", ignoreCase = true),
    )

    /** Android shows its question at most twice. After that only settings help. */
    private fun askToNotify(first: Boolean, result: MethodChannel.Result) {
        val prefs = getSharedPreferences("report", MODE_PRIVATE)
        val asked = prefs.getBoolean("asked", false)
        val needed = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        val canAsk = needed &&
            (!asked || shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS))
        if (asking != null || (Report.allowed(this) && Reminders.allowed(this)) || (first && (asked || !canAsk))) {
            return result.success(reportState())
        }
        if (canAsk) {
            prefs.edit().putBoolean("asked", true).apply()
            asking = result
            return requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK)
        }
        try {
            startActivity(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                } else {
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName"),
                    )
                },
            )
            result.success(reportState())
        } catch (e: ActivityNotFoundException) {
            result.error("failed", null, null)
        }
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<String>, grants: IntArray) {
        if (code != ASK) return super.onRequestPermissionsResult(code, names, grants)
        asking?.success(reportState())
        asking = null
    }

    /**
     * Whether [intent] is a tap on the notification. True only once for each:
     * Android gives the same intent again when it brings a closed app back.
     */
    private fun takeTap(intent: Intent?): Boolean {
        val tap = intent?.getLongExtra(Report.TAPPED, 0) ?: 0
        val prefs = getSharedPreferences("report", MODE_PRIVATE)
        val taken = prefs.getString("taps", "")!!.split(",").filter { it.isNotEmpty() }
        if (tap == 0L || "$tap" in taken) return false
        prefs.edit().putString("taps", (taken + "$tap").takeLast(50).joinToString(",")).commit()
        return true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (!takeTap(intent)) return
        val reminder = intent.getStringExtra(Reminders.KEY)
        if (reminder == null) reports?.invokeMethod("tapped", null)
        else reminders?.invokeMethod("tapped", reminder)
    }

    /** Works on the folder named in [call], even if another was picked since. */
    private fun work(call: MethodCall, result: MethodChannel.Result, action: (Vault) -> Any?) {
        val folder = Uri.parse(call.argument<String>("folder")!!)
        val reader = directFor(folder, look = call.method == "list")
        workers.execute {
            val reply: () -> Unit = try {
                val value = action(Vault(contentResolver, folder, reader));
                { result.success(value) }
            } catch (e: VaultException) {
                { result.error(e.code, e.message, null) }
            } catch (e: Exception) {
                { result.error("failed", e.javaClass.simpleName, null) }
            }
            runOnUiThread(reply)
        }
    }

    /**
     * Null while "All files access" is off. Turning it off restarts the app.
     * Each [look] asks Android again, which is too slow to do for every note.
     */
    private fun directFor(folder: Uri, look: Boolean): DirectReader? {
        direct?.let { (uri, reader) ->
            if (uri == folder) return reader
        }
        if (!look) return null
        val main = Handler(Looper.getMainLooper())
        val reader = DirectReader.of(this, folder) { path ->
            main.post { shown?.channel?.invokeMethod("changed", path) }
        } ?: return null
        direct?.second?.close()
        direct = folder to reader
        return reader
    }

    /** Opens Android's own switch for it. */
    private fun allowAllFiles(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return result.success(null)
        try {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName"),
                ),
            )
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("failed", null, null)
        }
    }

    /**
     * By vault name, which is the folder's name. Obsidian's links can also take
     * a full path, but Obsidian 1.16.2 on Android ignores those.
     */
    private fun openInObsidian(call: MethodCall, result: MethodChannel.Result) {
        val vault = nameOf(Uri.parse(call.argument<String>("folder")!!))
        val file = call.argument<String>("path")!!
        val link = Uri.parse("obsidian://open?vault=${Uri.encode(vault)}&file=${Uri.encode(file)}")
        try {
            startActivity(Intent(Intent.ACTION_VIEW, link).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("noObsidian", null, null)
        }
    }

    /** Asks where to save a file. Replies false if the user cancelled. */
    private fun saveCopy(call: MethodCall, result: MethodChannel.Result) {
        if (saving != null) return result.error("failed", "Already saving", null)
        saving = result to call.argument<ByteArray>("bytes")!!
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(
                Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")),
                SAVE,
            )
        } catch (e: Exception) {
            saving = null
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    private fun onSavePlace(place: Uri?) {
        val (result, bytes) = saving ?: return
        saving = null
        if (place == null) return result.success(false)
        workers.execute {
            val saved = try {
                contentResolver.openFileDescriptor(place, "rw")!!.use {
                    // Only ever fills the new, empty file. Never an existing one.
                    if (Os.fstat(it.fileDescriptor).st_size != 0L) throw IOException()
                    val data = ByteBuffer.wrap(bytes)
                    while (data.hasRemaining()) Os.write(it.fileDescriptor, data)
                    Os.fsync(it.fileDescriptor)
                }
                true
            } catch (e: Exception) {
                false
            }
            runOnUiThread {
                if (saved) result.success(true) else result.error("failed", null, null)
            }
        }
    }

    private fun prefs() = getSharedPreferences("vault", MODE_PRIVATE)

    private fun savedFolder(): Uri? = prefs().getString("folder", null)?.let(Uri::parse)

    private fun describe(folder: Uri) = listOf(folder.toString(), nameOf(folder))

    private fun nameOf(folder: Uri) = Vault.rootId(folder).substringAfterLast('/').substringAfterLast(':')

    private fun pick(result: MethodChannel.Result) {
        if (picking != null) return result.error("failed", "Already picking", null)
        picking = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), PICK)
        } catch (e: Exception) {
            picking = null
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == SAVE) {
            return onSavePlace(if (resultCode == Activity.RESULT_OK) data?.data else null)
        }
        if (requestCode != PICK) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(requestCode, resultCode, data)
        }
        val result = picking
        picking = null
        val folder = data?.data
        if (resultCode != Activity.RESULT_OK || folder == null) {
            result?.success(null)
            return
        }
        if (folder.authority != Vault.DEVICE_STORAGE) {
            result?.error("notOnDevice", null, null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(folder, READ_WRITE)
        } catch (e: SecurityException) {
            result?.error("failed", "Permission not granted", null)
            return
        }
        // Keep access to this one folder only.
        for (old in contentResolver.persistedUriPermissions) {
            if (old.uri != folder) contentResolver.releasePersistableUriPermission(old.uri, READ_WRITE)
        }
        prefs().edit().putString("folder", folder.toString()).commit()
        result?.success(describe(folder))
    }

    override fun onResume() {
        super.onResume()
        // Android can keep two Handle screens. Changes go to the one in use.
        shown = this
        // The last one may have been tapped away. Android clears it a moment later.
        Handler(Looper.getMainLooper()).postDelayed({ Reminders.bundle(applicationContext) }, 1000)
    }

    override fun onDestroy() {
        if (shown == this) shown = null
        // Lets a write in progress finish.
        workers.shutdown()
        super.onDestroy()
    }

    private companion object {
        /**
         * One for the whole app, used on the main thread. When Handle is closed
         * and reopened quickly, the old screen ends after the new one starts.
         */
        var direct: Pair<Uri, DirectReader>? = null
        var shown: MainActivity? = null

        const val PICK = 1
        const val SAVE = 2
        const val ASK = 3
        const val READ_WRITE =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
