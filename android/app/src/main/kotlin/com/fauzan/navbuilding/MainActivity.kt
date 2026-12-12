package com.fauzan.navbuilding

import android.app.Activity
import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var sensorChannelManager: SensorChannelManager? = null
    private var speechChannelManager: SpeechChannelManager? = null

    private var exportResult: MethodChannel.Result? = null
    private var exportBytes: ByteArray? = null

    @Deprecated("FlutterActivity uses onActivityResult for plugin interoperability")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (speechChannelManager?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (requestCode != 6021) return
        val result = exportResult ?: return
        val bytes = exportBytes
        exportResult = null
        exportBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            result.success(false)
            return
        }
        Thread {
            try {
                requireNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
                runOnUiThread { result.success(true) }
            } catch (e: Exception) {
                runOnUiThread { result.error("write_failed", "Gagal menulis PNG", null) }
            }
        }.start()
    }

    private var gnss: GnssDiagnostics? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "id.arahin.campus/export").setMethodCallHandler { call, result ->
            if (call.method != "savePng") {
                result.notImplemented()
            } else if (exportResult != null) {
                result.error("busy", "Penyimpanan sedang berlangsung", null)
            } else {
                exportBytes = call.argument<ByteArray>("bytes")
                exportResult = result
                try {
                    startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/png"
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    }, 6021)
                } catch (e: Exception) {
                    exportResult = null
                    exportBytes = null
                    result.error("picker_failed", "Pemilih berkas tidak tersedia", null)
                }
            }
        }
        gnss = GnssDiagnostics(this, flutterEngine.dartExecutor.binaryMessenger)
        sensorChannelManager = SensorChannelManager(
            context = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        speechChannelManager = SpeechChannelManager(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.fauzan.navbuilding/screen_wake",
        ).setMethodCallHandler { call, result ->
            if (call.method == "setKeepScreenOn") {
                val enabled = call.argument<Boolean>("enabled") ?: false
                runOnUiThread {
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        gnss?.resume()
        sensorChannelManager?.resumeAll()
    }

    override fun onPause() {
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        gnss?.pause()
        sensorChannelManager?.pauseAll()
        speechChannelManager?.pause()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        gnss?.dispose()
        gnss = null
        sensorChannelManager?.dispose()
        sensorChannelManager = null
        speechChannelManager?.dispose()
        speechChannelManager = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
