package com.lageos.betternotes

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
