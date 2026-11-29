package com.lageos.betternotes

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "betternotes/export")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exportToTree" -> {
                        val treeUri = Uri.parse(call.argument<String>("treeUri")!!)
                        val paths = call.argument<List<String>>("paths")!!
                        exportToTree(treeUri, paths, result)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "betternotes/backup")
            .setMethodCallHandler { call, result ->
                val treeUri = Uri.parse(call.argument<String>("treeUri")!!)
                fun id(name: String) = docUri(treeUri, call.argument<String>(name)!!)
                when (call.method) {
                    "persistPermission" -> inBackground(result) {
                        contentResolver.takePersistableUriPermission(
                            treeUri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        )
                        null
                    }
                    "releasePermission" -> inBackground(result) {
                        if (contentResolver.persistedUriPermissions.any { it.uri == treeUri }) {
                            contentResolver.releasePersistableUriPermission(
                                treeUri,
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            )
                        }
                        null
                    }
                    "list" -> inBackground(result) { listChildren(treeUri, id("id")) }
                    "createDirectory" -> inBackground(result) {
                        create(id("parent"), DocumentsContract.Document.MIME_TYPE_DIR, call.argument<String>("name")!!)
                            .toString()
                    }
                    "writeFile" -> inBackground(result) {
                        writeFile(
                            id("parent"), call.argument<String>("name")!!, File(call.argument<String>("source")!!),
                            call.argument<String>("existing")?.let { docUri(treeUri, it) }
                        )
                        null
                    }
                    "readFile" -> inBackground(result) {
                        val input = contentResolver.openInputStream(id("id"))
                            ?: throw IOException("can't read ${call.argument<String>("id")}")
                        input.use { inp -> File(call.argument<String>("destination")!!).outputStream().use { inp.copyTo(it) } }
                        null
                    }
                    "delete" -> inBackground(result) {
                        if (!DocumentsContract.deleteDocument(contentResolver, id("id"))) {
                            throw IOException("can't delete ${call.argument<String>("id")}")
                        }
                        null
                    }
                    "displayName" -> inBackground(result) {
                        displayName(docUri(treeUri, treeUri.toString()))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Runs [work] on a background thread and replies with its value, or the error. */
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        val main = Handler(Looper.getMainLooper())
        Thread {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("backup_failed", e.toString(), null) }
            }
        }.start()
    }

    // ---- Backup (P6-07): the operations `SafBackupTarget` (lib/core/backup/backup_target.dart)
    // needs. IDs are document URIs inside the picked tree; the tree URI itself stands for the
    // picked folder. The sync logic is in Dart (backup_sync.dart).

    private fun docUri(treeUri: Uri, id: String): Uri =
        if (id == treeUri.toString()) {
            DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))
        } else {
            Uri.parse(id)
        }

    private fun listChildren(treeUri: Uri, dir: Uri): List<Map<String, Any?>> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri, DocumentsContract.getDocumentId(dir)
        )
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val rows = mutableListOf<Map<String, Any?>>()
        val cursor = contentResolver.query(children, columns, null, null, null)
            ?: throw IOException("can't list $dir")
        cursor.use {
            while (it.moveToNext()) {
                rows.add(
                    mapOf(
                        "id" to DocumentsContract.buildDocumentUriUsingTree(treeUri, it.getString(0)).toString(),
                        "name" to it.getString(1),
                        "isDirectory" to (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR),
                        "size" to (if (it.isNull(3)) 0L else it.getLong(3)),
                        "modified" to (if (it.isNull(4)) 0L else it.getLong(4)),
                    )
                )
            }
        }
        return rows
    }

    /**
     * Copies [source] to [name] in [parent], replacing [existing]. Written under a temporary name
     * first; the old copy is deleted and the new one renamed only once it is complete. Providers
     * that can't rename get the old copy overwritten in place ("wt").
     */
    private fun writeFile(parent: Uri, name: String, source: File, existing: Uri?) {
        // application/octet-stream: providers keep the name as it is (no extension added).
        val mime = "application/octet-stream"
        val temp = create(parent, mime, name + TEMP_SUFFIX)
        copyFile(source, temp, "w")
        if (supportsRename(temp)) {
            if (existing != null) DocumentsContract.deleteDocument(contentResolver, existing)
            DocumentsContract.renameDocument(contentResolver, temp, name)
                ?: throw IOException("can't rename to $name")
        } else {
            copyFile(source, existing ?: create(parent, mime, name), "wt")
            DocumentsContract.deleteDocument(contentResolver, temp)
        }
    }

    private fun copyFile(source: File, doc: Uri, mode: String) {
        val output = contentResolver.openOutputStream(doc, mode) ?: throw IOException("can't write ${source.name}")
        output.use { out -> source.inputStream().use { it.copyTo(out) } }
    }

    private fun supportsRename(doc: Uri): Boolean =
        contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_FLAGS), null, null, null)?.use {
            it.moveToFirst() && (it.getInt(0) and DocumentsContract.Document.FLAG_SUPPORTS_RENAME) != 0
        } ?: false

    companion object {
        /** Same as `backupTempSuffix` in backup_target.dart. */
        private const val TEMP_SUFFIX = ".bnbackup-tmp"
    }

    /**
     * Export (P6-03): copies the files and folders at [paths] (app storage) into the folder the
     * user picked through the Storage Access Framework ([treeUri], from `FilePicker.pickDirectory`).
     * Writes only through that grant, so no storage permission is needed. Runs on a background
     * thread; replies with the folder's display name, or an error. Name clashes are resolved by
     * the provider (it never overwrites, usually `name (1).ext`).
     */
    private fun exportToTree(treeUri: Uri, paths: List<String>, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        Thread {
            try {
                val root = DocumentsContract.buildDocumentUriUsingTree(
                    treeUri, DocumentsContract.getTreeDocumentId(treeUri)
                )
                for (path in paths) copyInto(root, File(path))
                val name = displayName(root) ?: treeUri.toString()
                main.post { result.success(name) }
            } catch (e: Exception) {
                main.post { result.error("export_failed", e.toString(), null) }
            }
        }.start()
    }

    private fun copyInto(parent: Uri, source: File) {
        if (source.isDirectory) {
            val dir = create(parent, DocumentsContract.Document.MIME_TYPE_DIR, source.name)
            source.listFiles()?.forEach { copyInto(dir, it) }
        } else if (source.isFile) {
            val mime = MimeTypeMap.getSingleton()
                .getMimeTypeFromExtension(source.extension.lowercase())
                ?: "application/octet-stream"
            val doc = create(parent, mime, source.name)
            val output = contentResolver.openOutputStream(doc)
                ?: throw IOException("can't write ${source.name}")
            output.use { out -> source.inputStream().use { it.copyTo(out) } }
        }
    }

    private fun create(parent: Uri, mime: String, name: String): Uri =
        DocumentsContract.createDocument(contentResolver, parent, mime, name)
            ?: throw IOException("can't create $name")

    private fun displayName(doc: Uri): String? =
        contentResolver.query(
            doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null
        )?.use { if (it.moveToFirst()) it.getString(0) else null }
}
