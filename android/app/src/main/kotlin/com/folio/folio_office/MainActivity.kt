package com.folio.folio_office

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the storage access framework bridge used by the Dart side.
 *
 * Android has no shared filesystem the app may write to, so opening and saving
 * documents goes through ACTION_OPEN_DOCUMENT / ACTION_CREATE_DOCUMENT instead
 * of plain paths.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "folio_office/io"
    private val pickRequest = 4101
    private val saveRequest = 4102

    private var pendingPick: MethodChannel.Result? = null
    private var pendingSave: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> handlePick(call.argument<List<String>>("mimeTypes"), result)
                    "save" -> handleSave(
                        call.argument<String>("name"),
                        call.argument<ByteArray>("bytes"),
                        call.argument<String>("mime"),
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
    }

    private fun handlePick(mimeTypes: List<String>?, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "文件选择器已打开", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, (mimeTypes ?: listOf("*/*")).toTypedArray())
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, pickRequest)
        } catch (e: Exception) {
            pendingPick = null
            result.error("no_picker", e.message, null)
        }
    }

    private fun handleSave(
        fileName: String?,
        bytes: ByteArray?,
        mime: String?,
        result: MethodChannel.Result,
    ) {
        if (pendingSave != null) {
            result.error("busy", "保存对话框已打开", null)
            return
        }
        pendingSave = result
        pendingSaveBytes = bytes
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime ?: "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, fileName ?: "document")
        }
        try {
            startActivityForResult(intent, saveRequest)
        } catch (e: Exception) {
            pendingSave = null
            pendingSaveBytes = null
            result.error("no_picker", e.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        when (requestCode) {
            pickRequest -> {
                val result = pendingPick
                pendingPick = null
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result?.success(null)
                    return
                }
                try {
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    if (bytes == null) {
                        result?.success(null)
                    } else {
                        result?.success(mapOf("name" to displayName(uri), "bytes" to bytes))
                    }
                } catch (e: Exception) {
                    result?.error("read_failed", e.message, null)
                }
            }
            saveRequest -> {
                val result = pendingSave
                val bytes = pendingSaveBytes
                pendingSave = null
                pendingSaveBytes = null
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result?.success(null)
                    return
                }
                try {
                    contentResolver.openOutputStream(uri)?.use {
                        it.write(bytes ?: ByteArray(0))
                    }
                    result?.success(displayName(uri))
                } catch (e: Exception) {
                    result?.error("write_failed", e.message, null)
                }
            }
        }
    }

    private fun displayName(uri: Uri): String {
        var name = "document"
        try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) {
                    name = cursor.getString(index) ?: name
                }
            }
        } catch (_: Exception) {
        }
        return name
    }
}
