package dev.handle.handle

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.system.Os
import java.io.FileDescriptor
import java.io.FileNotFoundException
import java.nio.ByteBuffer
import java.util.concurrent.Callable
import java.util.concurrent.Executors

/** [code] is "lost" for the whole folder, or "missing" or "changed" for one note. */
class VaultException(val code: String) : Exception(code)

/**
 * Reads and overwrites notes in the one folder the user picked. [direct] only
 * speeds up [list] and [peek]. Without it, both use Android's folder access.
 */
class Vault(
    private val resolver: ContentResolver,
    private val tree: Uri,
    private val direct: DirectReader? = null,
) {

    private class Folder(val notes: List<Note>, val folders: List<String>)
    private class Note(val path: String, val time: Long, val size: Long)

    /** Paths, modified times and sizes of all `.md` files, outside hidden folders. */
    fun list(): List<Any> {
        val notes = ArrayList<Note>()
        // Without direct reading, Android takes about 2 ms per file here, so ask for several folders at once.
        val pool = Executors.newFixedThreadPool(6)
        requireFolder()
        direct?.stopWatching()
        try {
            var folders = listOf("")
            while (folders.isNotEmpty()) {
                val found = pool.invokeAll(folders.map { Callable { listFolder(it) } })
                    // Fails if any folder did. A partial list would look like deleted notes.
                    .map { it.get() }
                found.forEach { notes.addAll(it.notes) }
                folders = found.flatMap { it.folders }
            }
        } catch (e: Exception) {
            requireFolder()
            throw e
        } finally {
            pool.shutdown()
        }
        // A folder that has just gone lists as empty, so check again.
        requireFolder()
        return listOf(notes.map { it.path }, notes.map { it.time }, notes.map { it.size })
    }

    private fun listFolder(folder: String): Folder {
        val notes = ArrayList<Note>()
        val folders = ArrayList<String>()
        fun pathOf(name: String) = if (folder.isEmpty()) name else "$folder/$name"
        try {
            direct?.list(folder)?.let { entries ->
                for (e in entries) {
                    if (e.isFolder) folders.add(pathOf(e.name))
                    else notes.add(Note(pathOf(e.name), e.time, e.size))
                }
                return Folder(notes, folders)
            }
        } catch (e: Exception) {
            // Folder access decides whether the folder is really unreadable.
        }
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, idOf(folder))
        val cursor = resolver.query(children, COLUMNS, null, null, null)
            ?: throw FileNotFoundException()
        cursor.use {
            while (it.moveToNext()) {
                val name = it.getString(0) ?: continue
                if (name.startsWith(".")) continue
                val path = pathOf(name)
                if (it.getString(1) == Document.MIME_TYPE_DIR) {
                    folders.add(path)
                } else if (name.endsWith(".md", ignoreCase = true)) {
                    notes.add(Note(path, it.getLong(2), it.getLong(3)))
                }
            }
        }
        return Folder(notes, folders)
    }

    /** For showing a note. Everything around a write uses [read]. */
    fun peek(path: String): ByteArray = direct?.read(path) ?: read(path)

    fun read(path: String): ByteArray = onNote(path) { uri ->
        (resolver.openInputStream(uri) ?: throw FileNotFoundException()).use { it.readBytes() }
    }

    /**
     * Overwrites from the first byte, then sets the length. It never empties the
     * note first: repairing an interrupted write depends on that. Compares the
     * note with [expected] through the same open file, straight before writing.
     */
    fun write(path: String, expected: ByteArray, bytes: ByteArray) = onNote(path) { uri ->
        // Opening a missing file for writing would create it.
        if (!exists(uri)) throw FileNotFoundException()
        val file = resolver.openFileDescriptor(uri, "rw") ?: throw FileNotFoundException()
        file.use {
            val fd = it.fileDescriptor
            if (!holds(fd, expected)) throw VaultException("changed")
            val data = ByteBuffer.wrap(bytes)
            while (data.hasRemaining()) Os.pwrite(fd, data, data.position().toLong())
            Os.ftruncate(fd, bytes.size.toLong())
            Os.fsync(fd)
        }
    }

    /** Makes an empty note, and its folder if needed, or fails if the name is taken. */
    fun create(path: String) {
        // Never a hidden folder, or one outside the vault.
        if (path.split("/").any { it.isEmpty() || it.startsWith(".") }) throw FileNotFoundException()
        requireFolder()
        if (exists(documentUri(path))) throw VaultException("changed")
        for (i in path.indices.filter { path[it] == '/' }) {
            val folder = path.substring(0, i)
            if (!exists(documentUri(folder))) make(folder, Document.MIME_TYPE_DIR)
        }
        // This type keeps the name as it is on every Android version.
        make(path, "application/octet-stream")
    }

    private fun make(path: String, type: String) {
        val made = DocumentsContract.createDocument(
            resolver, documentUri(path.substringBeforeLast("/", "")), type, path.substringAfterLast("/"),
        ) ?: throw FileNotFoundException()
        // Android picks another name if this one was taken just now. That leaves
        // an empty extra note or folder, which is safer than deleting anything.
        if (DocumentsContract.getDocumentId(made) != idOf(path)) throw VaultException("changed")
    }

    private fun holds(fd: FileDescriptor, expected: ByteArray): Boolean {
        // One byte longer, to notice anything added at the end.
        val found = ByteBuffer.allocate(expected.size + 1)
        while (found.hasRemaining()) {
            if (Os.pread(fd, found, found.position().toLong()) <= 0) break
        }
        return found.position() == expected.size &&
            expected.contentEquals(found.array().copyOf(expected.size))
    }

    private fun <T> onNote(path: String, action: (Uri) -> T): T {
        val uri = documentUri(path)
        try {
            return action(uri)
        } catch (e: VaultException) {
            throw e
        } catch (e: Exception) {
            requireFolder()
            if (!exists(uri)) throw VaultException("missing")
            throw e
        }
    }

    private fun documentUri(path: String) =
        DocumentsContract.buildDocumentUriUsingTree(tree, idOf(path))

    private fun requireFolder() {
        if (!exists(documentUri(""))) {
            throw VaultException("lost")
        }
    }

    private fun exists(uri: Uri): Boolean = try {
        resolver.query(uri, arrayOf(Document.COLUMN_DOCUMENT_ID), null, null, null)
            ?.use { it.moveToFirst() } ?: false
    } catch (e: Exception) {
        // Missing, or permission was taken away.
        false
    }

    // For device storage, a document's ID is its folder's ID plus its path.
    private fun idOf(path: String): String {
        val root = rootId(tree)
        return if (path.isEmpty()) root else if (root.endsWith(":")) root + path else "$root/$path"
    }

    companion object {
        const val DEVICE_STORAGE = "com.android.externalstorage.documents"

        fun rootId(tree: Uri): String = DocumentsContract.getTreeDocumentId(tree)

        private val COLUMNS = arrayOf(
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_SIZE,
        )
    }
}
