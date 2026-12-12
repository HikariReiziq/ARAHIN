package com.fauzan.navbuilding

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Samsung OneUI & Android 14-16 hardened Speech-to-Text channel inspired by
 * `csdcorp/speech_to_text`'s `androidIntentLookup` architecture:
 *  1. Queries `RecognitionService.SERVICE_INTERFACE` explicitly and prioritizes
 *     `com.google.android.tts` (`GoogleTTSRecognitionService`) / Google App,
 *     deliberately skipping Android System Intelligence (`com.google.android.as`)
 *     which rejects third-party apps with `ERROR_CLIENT (5)` on Samsung Android 15/16.
 *  2. Serializes create/listen/cancel/destroy strictly on the Main Looper with
 *     teardown guards to prevent `ERROR_RECOGNIZER_BUSY (8)`.
 *  3. Provides an automatic OS-level fallback via `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`
 *     (`startActivityForResult`) so voice search remains reliable across all OEMs.
 */
class SpeechChannelManager(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler {

    companion object {
        const val SYSTEM_SPEECH_REQ_CODE = 6022
        private const val METHOD_CHANNEL = "id.arahin.campus/speech"
        private const val EVENT_CHANNEL = "id.arahin.campus/speech_events"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)

    private var eventSink: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null
    private var isListening = false
    private var lastLocale = "id-ID"
    private var pendingSystemDialogResult: MethodChannel.Result? = null
    private var lastStopTimestampMs = 0L

    init {
        eventChannel.setStreamHandler(this)
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> {
                    val comp = resolveRecognitionComponent()
                    val hasActivity = hasSystemSpeechActivity()
                    result.success(
                        mapOf(
                            "available" to (comp != null || SpeechRecognizer.isRecognitionAvailable(activity) || hasActivity),
                            "serviceComponent" to comp?.flattenToShortString(),
                            "hasSystemDialog" to hasActivity,
                        ),
                    )
                }

                "startListening" -> {
                    val locale = call.argument<String>("locale")?.ifBlank { "id-ID" } ?: "id-ID"
                    lastLocale = locale
                    startListeningOnMain(locale, result)
                }

                "stopListening" -> {
                    stopListeningOnMain()
                    result.success(true)
                }

                "cancel" -> {
                    cancelOnMain()
                    result.success(true)
                }

                "launchSystemDialog" -> {
                    val locale = call.argument<String>("locale")?.ifBlank { "id-ID" } ?: "id-ID"
                    val prompt = call.argument<String>("prompt") ?: "Ucapkan nama ruangan atau tujuan"
                    launchSystemSpeechDialog(locale, prompt, result)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun emit(type: String, extra: Map<String, Any?> = emptyMap()) {
        mainHandler.post {
            val payload = HashMap<String, Any?>()
            payload["type"] = type
            payload.putAll(extra)
            eventSink?.success(payload)
        }
    }

    /**
     * Explicit `androidIntentLookup` service selector: prefers Google's public
     * Speech Services (`com.google.android.tts`) or Google App, skipping
     * privileged system-only `com.google.android.as` (`AiAiSpeechRecognitionService`).
     */
    private fun resolveRecognitionComponent(): ComponentName? {
        return try {
            val intent = Intent(RecognitionService.SERVICE_INTERFACE)
            val services = activity.packageManager.queryIntentServices(intent, 0)
            if (services.isEmpty()) return null

            val candidates = services
                .mapNotNull { it.serviceInfo }
                .filter { info ->
                    val pkg = info.packageName ?: ""
                    pkg != "com.google.android.as" && !info.name.contains("AiAi", ignoreCase = true)
                }

            val preferred =
                candidates.firstOrNull { it.packageName == "com.google.android.tts" }
                    ?: candidates.firstOrNull { it.packageName == "com.google.android.googlequicksearchbox" }
                    ?: candidates.firstOrNull { it.packageName.startsWith("com.google.") }
                    ?: candidates.firstOrNull()

            preferred?.let { ComponentName(it.packageName, it.name) }
        } catch (_: Exception) {
            null
        }
    }

    private fun hasSystemSpeechActivity(): Boolean {
        return try {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            activity.packageManager.queryIntentActivities(intent, 0).isNotEmpty()
        } catch (_: Exception) {
            false
        }
    }

    private fun startListeningOnMain(locale: String, result: MethodChannel.Result) {
        mainHandler.post {
            try {
                destroyRecognizerLocked()
                val elapsed = System.currentTimeMillis() - lastStopTimestampMs
                val delayMs = if (elapsed in 0..220) 220 - elapsed else 0L
                mainHandler.postDelayed({
                    try {
                        val comp = resolveRecognitionComponent()
                        val sr = if (comp != null) {
                            SpeechRecognizer.createSpeechRecognizer(activity, comp)
                        } else if (SpeechRecognizer.isRecognitionAvailable(activity)) {
                            SpeechRecognizer.createSpeechRecognizer(activity)
                        } else {
                            null
                        }

                        if (sr == null) {
                            result.success(false)
                            emit(
                                "error",
                                mapOf(
                                    "code" to -1,
                                    "message" to "Layanan pengenal suara tidak ditemukan di perangkat ini.",
                                    "suggestSystemDialog" to hasSystemSpeechActivity(),
                                ),
                            )
                            return@postDelayed
                        }

                        sr.setRecognitionListener(createListener())
                        recognizer = sr
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(
                                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                            )
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.packageName)
                            putExtra(
                                RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                                1800L,
                            )
                            putExtra(
                                RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS,
                                1500L,
                            )
                        }
                        isListening = true
                        sr.startListening(intent)
                        emit("listening")
                        result.success(true)
                    } catch (e: Exception) {
                        isListening = false
                        destroyRecognizerLocked()
                        result.success(false)
                        emit(
                            "error",
                            mapOf(
                                "code" to SpeechRecognizer.ERROR_CLIENT,
                                "message" to "Mikrofon suara gagal dimulai. Coba dialog suara sistem.",
                                "suggestSystemDialog" to hasSystemSpeechActivity(),
                            ),
                        )
                    }
                }, delayMs)
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun stopListeningOnMain() {
        mainHandler.post {
            try {
                if (isListening) {
                    recognizer?.stopListening()
                }
            } catch (_: Exception) {
            } finally {
                isListening = false
                lastStopTimestampMs = System.currentTimeMillis()
            }
        }
    }

    private fun cancelOnMain() {
        mainHandler.post {
            destroyRecognizerLocked()
            emit("ended")
        }
    }

    private fun destroyRecognizerLocked() {
        isListening = false
        val sr = recognizer
        recognizer = null
        if (sr != null) {
            try {
                sr.cancel()
            } catch (_: Exception) {
            }
            try {
                sr.destroy()
            } catch (_: Exception) {
            }
            lastStopTimestampMs = System.currentTimeMillis()
        }
    }

    private fun launchSystemSpeechDialog(
        locale: String,
        prompt: String,
        result: MethodChannel.Result,
    ) {
        if (pendingSystemDialogResult != null) {
            result.error("busy", "Dialog suara sedang terbuka", null)
            return
        }
        mainHandler.post {
            destroyRecognizerLocked()
            try {
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(
                        RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                    )
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                    putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                }
                pendingSystemDialogResult = result
                activity.startActivityForResult(intent, SYSTEM_SPEECH_REQ_CODE)
            } catch (_: Exception) {
                pendingSystemDialogResult = null
                result.error("unavailable", "Dialog suara sistem tidak tersedia di perangkat ini", null)
            }
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SYSTEM_SPEECH_REQ_CODE) return false
        val pending = pendingSystemDialogResult
        pendingSystemDialogResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            pending?.success(null)
            return true
        }
        val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
        val best = matches?.firstOrNull()?.trim()
        pending?.success(best)
        if (!best.isNullOrEmpty()) {
            emit("final", mapOf("text" to best))
        }
        return true
    }

    private fun createListener(): RecognitionListener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {
            emit("ready")
        }

        override fun onBeginningOfSpeech() {
            emit("speech_start")
        }

        override fun onRmsChanged(rmsdB: Float) {
            emit("rms", mapOf("rms" to rmsdB.toDouble()))
        }

        override fun onBufferReceived(buffer: ByteArray?) {}

        override fun onEndOfSpeech() {
            isListening = false
            emit("speech_end")
        }

        override fun onError(error: Int) {
            isListening = false
            destroyRecognizerLocked()
            val suggestDialog = error == SpeechRecognizer.ERROR_CLIENT ||
                error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ||
                error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY ||
                error == SpeechRecognizer.ERROR_SERVER
            val msg = when (error) {
                SpeechRecognizer.ERROR_AUDIO -> "Gagal merekam audio dari mikrofon."
                SpeechRecognizer.ERROR_CLIENT -> "Layanan suara bawaan sedang sibuk. Gunakan dialog suara sistem."
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Izin mikrofon diperlukan untuk pencarian suara."
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                    "Koneksi internet dibutuhkan oleh layanan suara Google."
                SpeechRecognizer.ERROR_NO_MATCH -> "Ucapan belum terdengar jelas. Coba ucapkan lagi lebih dekat."
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Pengenal suara sedang sibuk. Tunggu sebentar lalu ketuk lagi."
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Tidak ada suara yang terdeteksi. Ketuk mikrofon lalu mulai berbicara."
                else -> "Pengenal suara belum merespons (kode $error)."
            }
            emit(
                "error",
                mapOf(
                    "code" to error,
                    "message" to msg,
                    "suggestSystemDialog" to (suggestDialog && hasSystemSpeechActivity()),
                ),
            )
        }

        override fun onResults(results: Bundle?) {
            isListening = false
            val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            val best = matches?.firstOrNull()?.trim() ?: ""
            destroyRecognizerLocked()
            emit("final", mapOf("text" to best))
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            val partial = matches?.firstOrNull()?.trim() ?: ""
            if (partial.isNotEmpty()) {
                emit("partial", mapOf("text" to partial))
            }
        }

        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    fun pause() {
        mainHandler.post { destroyRecognizerLocked() }
    }

    fun dispose() {
        mainHandler.post { destroyRecognizerLocked() }
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        pendingSystemDialogResult = null
    }
}
