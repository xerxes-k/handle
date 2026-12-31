package dev.handle.handle

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.FileObserver
import android.os.Process
import android.os.storage.StorageManager
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import java.io.File
import java.io.FileInputStream
import java.io.IOException

/**
 * Lists, reads and watches notes straight from storage, about ten times faster
 * than through Android's folder access. It needs "All files access", so this
 * code, not Android, must keep it inside the picked folder: every read goes
 * through [note]. It never writes. [Vault] does that, through folder access.
 */
class DirectReader private constructor(
    private val root: File,
    private val granted: () -> Boolean,
    /** Null not to watch. */
    private val onChange: ((String?) -> Unit)?,
) {
    private val watchers = HashMap<String, FileObserver>()
    private var closed = false

    class Entry(val name: String, val isFolder: Boolean, val time: Long, val size: Long)

    /** Folders and `.md` files in [folder], and reports later changes there. */
    fun list(folder: String): List<Entry> {
        if (!granted()) throw IOException()
        val dir = inside(folder) ?: throw IOException()
        // Watch first, so that nothing slips in between.
        if (onChange != null) synchronized(watchers) {
            if (!closed) watchers.getOrPut(folder) { watch(folder, dir, onChange) }
        }
        return (dir.list() ?: throw IOException()).mapNotNull { name ->
            if (name.startsWith(".")) return@mapNotNull null
            // Null if it has just gone. Links are neither files nor folders here.
            val stat = stat(File(dir, name)) ?: return@mapNotNull null
            val isFolder = OsConstants.S_ISDIR(stat.st_mode)
            if (!isFolder && !(isNote(name) && OsConstants.S_ISREG(stat.st_mode))) {
                return@mapNotNull null
            }
            val time = stat.st_mtim.tv_sec * 1000 + stat.st_mtim.tv_nsec / 1_000_000
            Entry(name, isFolder, time, stat.st_size)
        }
    }

    /** Null if it isn't a readable note in the folder. */
    fun read(path: String): ByteArray? = try {
        // Asked every time, as Android would.
        (if (granted()) note(path) else null)?.let { file -> FileInputStream(file).use { it.readBytes() } }
    } catch (e: IOException) {
        null
    }

    /**
     * Call before listing the whole vault, which then starts every watch again.
     * Android keeps one watch per folder, whatever its name, and stopping any
     * observer ends it for all. So after a rename, a kept or late-stopped one
     * would silence the new one.
     */
    fun stopWatching() = synchronized(watchers) {
        watchers.values.forEach { it.stopWatching() }
        watchers.clear()
    }

    fun close() = synchronized(watchers) {
        closed = true
        stopWatching()
    }

    private fun note(path: String): File? {
        if (!isNote(path)) return null
        val file = inside(path) ?: return null
        return if (stat(file)?.let { OsConstants.S_ISREG(it.st_mode) } == true) file else null
    }

    /** Null if [path] is hidden, or leaves the folder by `..` or a link. */
    private fun inside(path: String): File? {
        if (path.isEmpty()) return root
        if (path.split('/').any { it.isEmpty() || it.startsWith(".") }) return null
        val file = File(root, path)
        return if (file.canonicalPath == file.path) file else null
    }

    @Suppress("DEPRECATION") // The newer one needs Android 10.
    private fun watch(folder: String, dir: File, onChange: (String?) -> Unit) = object : FileObserver(dir.path, CHANGES) {
        override fun onEvent(event: Int, name: String?) {
            when {
                // A whole folder came or went.
                event and (DELETE_SELF or MOVE_SELF or IS_FOLDER) != 0 -> onChange(null)
                name == null || name.startsWith(".") || !isNote(name) -> {}
                else -> onChange(if (folder.isEmpty()) name else "$folder/$name")
            }
        }
    }.apply { startWatching() }

    companion object {
        private const val IS_FOLDER = 0x40000000
        private const val CHANGES = FileObserver.CLOSE_WRITE or FileObserver.CREATE or
            FileObserver.DELETE or FileObserver.MOVED_FROM or FileObserver.MOVED_TO or
            FileObserver.DELETE_SELF or FileObserver.MOVE_SELF

        private fun isNote(name: String) = name.endsWith(".md", ignoreCase = true)

        /** Doesn't follow links. Null only if there is nothing there. */
        private fun stat(file: File): StructStat? = try {
            Os.lstat(file.path)
        } catch (e: ErrnoException) {
            if (e.errno != OsConstants.ENOENT) throw IOException(e)
            null
        }

        /** Null if Android has no such permission, before Android 11. */
        fun allowed(): Boolean? =
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) null
            else Environment.isExternalStorageManager()

        /** Null unless it is allowed and the user picked [tree]. */
        fun of(context: Context, tree: Uri, onChange: ((String?) -> Unit)?): DirectReader? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || allowed() != true) return null
            val app = context.applicationContext
            val granted = {
                app.checkUriPermission(
                    tree, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION,
                ) == PackageManager.PERMISSION_GRANTED
            }
            if (!granted()) return null
            val (volume, path) = Vault.rootId(tree).split(":", limit = 2)
                .takeIf { it.size == 2 } ?: return null
            val storage = if (volume == "primary") {
                Environment.getExternalStorageDirectory()
            } else {
                context.getSystemService(StorageManager::class.java)
                    .storageVolumes.find { it.uuid == volume }?.directory
            } ?: return null
            if (path.split('/').any { it == ".." || it == "." }) return null
            val root = (if (path.isEmpty()) storage else File(storage, path)).canonicalFile
            return if (root.isDirectory) DirectReader(root, granted, onChange) else null
        }
    }
}
