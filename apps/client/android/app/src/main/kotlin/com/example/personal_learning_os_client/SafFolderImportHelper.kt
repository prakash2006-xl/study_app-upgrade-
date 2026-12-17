package com.example.personal_learning_os_client

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * Helper for importing an entire Android Storage Access Framework (SAF)
 * directory tree recursively into app-private storage without requiring
 * broad filesystem permissions.
 */
object SafFolderImportHelper {
    const val CHANNEL = "com.example.personal_learning_os_client/saf_import"
    const val REQ_CODE_TREE = 4201

    private val allowedExtensions = setOf(
        "pdf", "txt", "md", "docx", "pptx", "png", "jpg", "jpeg", "webp"
    )

    private var pendingResult: MethodChannel.Result? = null

    fun launchFolderPicker(activity: Activity, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("PICKER_ACTIVE", "A folder picker is already open.", null)
            return
        }
        pendingResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        activity.startActivityForResult(intent, REQ_CODE_TREE)
    }

    fun handleActivityResult(
        context: Context,
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ): Boolean {
        if (requestCode != REQ_CODE_TREE) return false
        val result = pendingResult
        pendingResult = null
        if (result == null) return true

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return true
        }

        val treeUri = data.data!!
        Thread {
            try {
                val flags = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
                if (flags != 0) {
                    try {
                        context.contentResolver.takePersistableUriPermission(treeUri, flags)
                    } catch (_: SecurityException) {
                        // Persistable grant is optional; immediate read grant still works.
                    }
                }
                val payload = copyTreeToStaging(context, treeUri)
                (context as? Activity)?.runOnUiThread { result.success(payload) }
                    ?: result.success(payload)
            } catch (e: Exception) {
                (context as? Activity)?.runOnUiThread {
                    result.error("SAF_IMPORT_ERROR", e.localizedMessage ?: "Failed to import folder", null)
                } ?: result.error("SAF_IMPORT_ERROR", e.localizedMessage ?: "Failed to import folder", null)
            }
        }.start()
        return true
    }

    private fun copyTreeToStaging(context: Context, treeUri: Uri): Map<String, Any> {
        val resolver = context.contentResolver
        val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocId)
        val rootName = queryDisplayName(context, rootDocUri) ?: "Imported Folder"

        val stagingRoot = File(context.cacheDir, "saf_import_${UUID.randomUUID()}")
        stagingRoot.mkdirs()

        val folders = mutableListOf<String>()
        val files = mutableListOf<Map<String, String>>()

        fun walk(parentDocId: String, relativeDir: String) {
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
            val projection = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE
            )
            resolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_MIME_TYPE)

                while (cursor.moveToNext()) {
                    val docId = cursor.getString(idIdx) ?: continue
                    val name = cursor.getString(nameIdx) ?: continue
                    val mime = cursor.getString(mimeIdx) ?: ""

                    if (name.startsWith(".")) continue

                    if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        val subRel = if (relativeDir.isEmpty()) name else "$relativeDir/$name"
                        folders.add(subRel)
                        walk(docId, subRel)
                    } else {
                        val ext = name.substringAfterLast('.', "").lowercase()
                        if (ext !in allowedExtensions) continue

                        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                        val stagedFile = File(stagingRoot, "${UUID.randomUUID()}_$name")
                        resolver.openInputStream(docUri)?.use { input ->
                            FileOutputStream(stagedFile).use { output ->
                                input.copyTo(output)
                            }
                        }
                        if (stagedFile.exists()) {
                            files.add(
                                mapOf(
                                    "name" to name,
                                    "relativeFolder" to relativeDir,
                                    "localPath" to stagedFile.absolutePath
                                )
                            )
                        }
                    }
                }
            }
        }

        walk(rootDocId, "")
        return mapOf(
            "rootName" to rootName,
            "folders" to folders,
            "files" to files
        )
    }

    private fun queryDisplayName(context: Context, docUri: Uri): String? {
        return context.contentResolver.query(
            docUri,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }
}
