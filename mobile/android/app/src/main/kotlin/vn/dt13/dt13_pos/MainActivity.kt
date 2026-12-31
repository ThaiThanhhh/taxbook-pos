package vn.dt13.dt13_pos

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val FILE_EXPORT_CHANNEL = "vn.dt13.dt13_pos/file_export"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILE_EXPORT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method != "saveToDownloads") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val rawName = call.argument<String>("fileName")?.trim().orEmpty()
            val mimeType = call.argument<String>("mimeType")?.trim()
                ?.ifEmpty { "application/octet-stream" } ?: "application/octet-stream"
            val bytes = call.argument<ByteArray>("bytes")
            val openAfterSave = call.argument<Boolean>("openAfterSave") ?: true

            if (rawName.isEmpty() || bytes == null || bytes.isEmpty()) {
                result.error("INVALID_ARGS", "Thiếu tên tệp hoặc dữ liệu cần lưu.", null)
                return@setMethodCallHandler
            }

            val safeName = sanitizeFileName(rawName)
            try {
                val saved = saveFileToDownloads(safeName, mimeType, bytes, openAfterSave)
                result.success(saved)
            } catch (error: Exception) {
                result.error("EXPORT_FAILED", error.message ?: "Không thể lưu tệp.", null)
            }
        }
    }

    private fun sanitizeFileName(name: String): String {
        val base = name.substringAfterLast('/').substringAfterLast('\\')
        val cleaned = base.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        return if (cleaned.isBlank()) "taxbook_export.bin" else cleaned
    }

    private fun saveFileToDownloads(
        fileName: String,
        mimeType: String,
        bytes: ByteArray,
        openAfterSave: Boolean,
    ): Map<String, Any?> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không thể tạo tệp trong thư mục Tải xuống.")
            try {
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IllegalStateException("Không thể mở luồng ghi tệp.")

                val readyValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, readyValues, null, null)
            } catch (error: Exception) {
                resolver.delete(uri, null, null)
                throw error
            }

            val opened = if (openAfterSave) tryOpenContentUri(uri, mimeType) else false
            return mapOf(
                "fileName" to fileName,
                "location" to "Tải xuống/$fileName",
                "uri" to uri.toString(),
                "opened" to opened,
            )
        }

        val dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        if (!dir.exists()) dir.mkdirs()
        val file = File(dir, fileName)
        file.writeBytes(bytes)
        return mapOf(
            "fileName" to fileName,
            "location" to file.absolutePath,
            "uri" to null,
            "opened" to false,
        )
    }

    private fun tryOpenContentUri(uri: Uri, mimeType: String): Boolean {
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(viewIntent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
