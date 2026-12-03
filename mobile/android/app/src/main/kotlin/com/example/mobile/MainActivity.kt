package com.example.mobile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

/** Android document picker using the OS Storage Access Framework, without a Gradle plugin. */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "pandora/contract_documents"
        private const val PICK_CONTRACT = 0x5A21
        private const val MAX_BYTES = 15L * 1024 * 1024
        private val ALLOWED_EXTENSIONS = setOf("pdf", "doc", "docx", "jpg", "jpeg", "png")
        private val MIME_TYPES = arrayOf(
            "application/pdf", "application/msword",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "image/jpeg", "image/png"
        )
    }

    private var pendingPick: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickContract" -> pickContract(result)
                    "openDocumentUrl" -> openDocumentUrl(call.argument<String>("url"), result)
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun pickContract(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "正在选择合同文件，请先完成上一次操作", null)
            return
        }
        pendingPick = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, MIME_TYPES)
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivityForResult(intent, PICK_CONTRACT)
        } catch (_: Exception) {
            pendingPick = null
            result.error("PICK_UNAVAILABLE", "无法打开系统文件选择器", null)
        }
    }

    @Deprecated("Uses the FlutterActivity activity-result callback for the system file picker")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_CONTRACT) return
        val callback = pendingPick ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingPick = null
            callback.success(null)
            return
        }
        // A cloud-backed provider can be slow. Do not copy the file on the UI thread.
        Thread {
            var temp: File? = null
            try {
                val name = contractName(uri)
                val extension = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
                if (extension !in ALLOWED_EXTENSIONS) {
                    throw DocumentException("FORMAT", "仅支持 PDF、DOC、DOCX、JPG、JPEG、PNG 文件")
                }
                val target = File.createTempFile("pandora_contract_", ".$extension", cacheDir)
                temp = target
                var size = 0L
                val input = contentResolver.openInputStream(uri)
                    ?: throw DocumentException("READ_FAILED", "无法读取所选文件")
                input.use { source ->
                    target.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val count = source.read(buffer)
                            if (count < 0) break
                            size += count
                            if (size > MAX_BYTES) {
                                throw DocumentException("TOO_LARGE", "合同文件不能超过 15 MB")
                            }
                            output.write(buffer, 0, count)
                        }
                    }
                }
                if (size == 0L) throw DocumentException("EMPTY", "合同文件为空")
                runOnUiThread {
                    if (pendingPick === callback && !isDestroyed) {
                        pendingPick = null
                        callback.success(mapOf("path" to target.absolutePath, "name" to name, "size" to size))
                    } else {
                        target.delete()
                    }
                }
            } catch (error: Exception) {
                temp?.delete()
                val code = if (error is DocumentException) error.code else "READ_FAILED"
                val message = if (error is DocumentException) error.message else "无法读取所选合同文件，请重新选择"
                runOnUiThread {
                    if (pendingPick === callback && !isDestroyed) {
                        pendingPick = null
                        callback.error(code, message, null)
                    }
                }
            }
        }.start()
    }

    private fun contractName(uri: Uri): String {
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (column >= 0 && cursor.moveToFirst()) cursor.getString(column) else null
            } ?: throw DocumentException("READ_FAILED", "无法获取合同文件名")
        // Never use a provider-supplied name as a filesystem path.
        val safeName = name.substringAfterLast('/').substringAfterLast('\\')
            .filterNot { it.isISOControl() }.trim()
        if (safeName.isEmpty() || safeName.length > 255) {
            throw DocumentException("FORMAT", "合同文件名无效或过长")
        }
        return safeName
    }

    private fun openDocumentUrl(raw: String?, result: MethodChannel.Result) {
        try {
            val uri = Uri.parse(raw ?: "")
            if (uri.scheme?.lowercase(Locale.ROOT) !in setOf("http", "https") || uri.host.isNullOrBlank()) {
                result.error("INVALID_URL", "服务端未提供有效的授权文件地址", null)
                return
            }
            val intent = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
            startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.error("OPEN_FAILED", "无法打开合同文件，请检查是否安装浏览器", null)
        }
    }

    override fun onDestroy() {
        pendingPick?.error("CANCELLED", "文件选择已结束，请重新操作", null)
        pendingPick = null
        super.onDestroy()
    }

    private class DocumentException(val code: String, override val message: String) : Exception(message)
}
