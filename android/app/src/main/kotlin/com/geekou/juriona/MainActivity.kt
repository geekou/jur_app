package com.geekou.juriona

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val exportRequest = 7301
    private var pendingExport: Pair<File, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "juriona/document_export")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                if (path == null || name == null || pendingExport != null) {
                    result.error("EXPORT_UNAVAILABLE", "Cannot start file export", null)
                    return@setMethodCallHandler
                }
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = call.argument<String>("mimeType")?.substringBefore(';')
                        ?.takeIf { it.contains('/') }
                        ?: "application/octet-stream"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                pendingExport = File(path) to result
                try {
                    startActivityForResult(intent, exportRequest)
                } catch (error: RuntimeException) {
                    pendingExport = null
                    result.error("EXPORT_UNAVAILABLE", error.message, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != exportRequest) return
        val (source, result) = pendingExport ?: return
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            pendingExport = null
            result.success(false)
            return
        }
        Thread {
            val failure = runCatching {
                source.inputStream().use { input ->
                    val output = contentResolver.openOutputStream(destination, "wt")
                        ?: throw IOException("Could not open selected file")
                    output.use { input.copyTo(it) }
                }
            }.exceptionOrNull()
            runOnUiThread {
                pendingExport = null
                if (failure == null) result.success(true)
                else result.error("EXPORT_FAILED", failure.message, null)
            }
        }.start()
    }
}
