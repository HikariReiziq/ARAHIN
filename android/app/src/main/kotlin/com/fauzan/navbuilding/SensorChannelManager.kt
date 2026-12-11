package com.fauzan.navbuilding

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.view.Surface
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.sqrt

/**
 * Manages Android hardware sensor [EventChannel] streams and availability queries.
 * Listeners are only registered while Flutter actively listens and the Activity is resumed.
 */
class SensorChannelManager(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    private val controlChannel = MethodChannel(messenger, CHANNEL_CONTROL)
    private val streamHandlers: List<Pair<EventChannel, ManagedSensorStreamHandler>>

    init {
        controlChannel.setMethodCallHandler(this)

        streamHandlers = listOf(
            EventChannel(messenger, CHANNEL_STEP_DETECTOR) to StepDetectorStreamHandler(),
            EventChannel(messenger, CHANNEL_GAME_ROTATION_VECTOR) to SensorStreamHandler(
                sensorType = Sensor.TYPE_GAME_ROTATION_VECTOR,
                samplingPeriodUs = SensorManager.SENSOR_DELAY_GAME,
                mapper = { event ->
                    val (yawDeg, pitchDeg, rollDeg) = computeOrientationDeg(event.values)
                    mapOf(
                        "timestampNs" to event.timestamp,
                        "yawDeg" to yawDeg,
                        "pitchDeg" to pitchDeg,
                        "rollDeg" to rollDeg,
                    )
                },
            ),
            EventChannel(messenger, CHANNEL_ROTATION_VECTOR) to SensorStreamHandler(
                sensorType = Sensor.TYPE_ROTATION_VECTOR,
                samplingPeriodUs = SensorManager.SENSOR_DELAY_GAME,
                mapper = { event ->
                    val (azimuthDeg, _, _) = computeOrientationDeg(event.values)
                    mapOf(
                        "timestampNs" to event.timestamp,
                        "azimuthDeg" to azimuthDeg,
                        "accuracy" to event.accuracy,
                    )
                },
            ),
            EventChannel(messenger, CHANNEL_PRESSURE) to SensorStreamHandler(
                sensorType = Sensor.TYPE_PRESSURE,
                samplingPeriodUs = SensorManager.SENSOR_DELAY_NORMAL,
                mapper = { event ->
                    mapOf(
                        "timestampNs" to event.timestamp,
                        "hpa" to (event.values.firstOrNull()?.toDouble() ?: 0.0),
                    )
                },
            ),
            EventChannel(messenger, CHANNEL_ACCELEROMETER) to SensorStreamHandler(
                sensorType = Sensor.TYPE_ACCELEROMETER,
                samplingPeriodUs = SensorManager.SENSOR_DELAY_UI,
                mapper = { event ->
                    val x = event.values.getOrElse(0) { 0f }.toDouble()
                    val y = event.values.getOrElse(1) { 0f }.toDouble()
                    val z = event.values.getOrElse(2) { 0f }.toDouble()
                    mapOf(
                        "timestampNs" to event.timestamp,
                        "x" to x,
                        "y" to y,
                        "z" to z,
                        "magnitude" to sqrt(x * x + y * y + z * z),
                    )
                },
            ),
            EventChannel(messenger, CHANNEL_MAGNETIC_FIELD) to SensorStreamHandler(
                sensorType = Sensor.TYPE_MAGNETIC_FIELD,
                samplingPeriodUs = SensorManager.SENSOR_DELAY_UI,
                mapper = { event ->
                    val x = event.values.getOrElse(0) { 0f }.toDouble()
                    val y = event.values.getOrElse(1) { 0f }.toDouble()
                    val z = event.values.getOrElse(2) { 0f }.toDouble()
                    mapOf(
                        "timestampNs" to event.timestamp,
                        "x" to x,
                        "y" to y,
                        "z" to z,
                        "magnitudeUt" to sqrt(x * x + y * y + z * z),
                        "accuracy" to event.accuracy,
                    )
                },
            ),
        )

        for ((channel, handler) in streamHandlers) {
            channel.setStreamHandler(handler)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "declination" -> {
                val lat = call.argument<Double>("latitude")
                val lon = call.argument<Double>("longitude")
                if (lat == null || lon == null) result.error("POINT", "Koordinat diperlukan", null)
                else result.success(android.hardware.GeomagneticField(lat.toFloat(), lon.toFloat(),
                    (call.argument<Double>("altitude") ?: 0.0).toFloat(), System.currentTimeMillis()).declination.toDouble())
            }
            "getAvailability" -> result.success(queryAvailability())
            else -> result.notImplemented()
        }
    }

    fun pauseAll() {
        for ((_, handler) in streamHandlers) {
            handler.unregister()
        }
    }

    fun resumeAll() {
        for ((_, handler) in streamHandlers) {
            handler.registerIfListening()
        }
    }

    fun dispose() {
        controlChannel.setMethodCallHandler(null)
        for ((channel, handler) in streamHandlers) {
            handler.unregister()
            channel.setStreamHandler(null)
        }
    }

    private fun queryAvailability(): Map<String, Boolean> {
        return mapOf(
            "stepDetector" to (sensorManager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR) != null),
            "gameRotationVector" to (sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR) != null),
            "rotationVector" to (sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) != null),
            "pressure" to (sensorManager.getDefaultSensor(Sensor.TYPE_PRESSURE) != null),
            "accelerometer" to (sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null),
            "magneticField" to (sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null),
        )
    }

    private fun computeOrientationDeg(values: FloatArray): Triple<Double, Double, Double> {
        val rotationMatrix = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(rotationMatrix, values)
        val remapped = OrientationMath.remapRotationMatrixForDisplay(
            rotationMatrix,
            currentDisplayRotation(),
        )
        return OrientationMath.extractOrientationDeg(remapped)
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                context.display.rotation
            } else {
                val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
                wm?.defaultDisplay?.rotation ?: Surface.ROTATION_0
            }
        } catch (_: Throwable) {
            Surface.ROTATION_0
        }
    }

    private interface ManagedSensorStreamHandler : EventChannel.StreamHandler {
        fun registerIfListening()
        fun unregister()
    }

    /**
     * Dual-mode step detector:
     * - Primary: Android hardware [Sensor.TYPE_STEP_DETECTOR] registered with
     *   `maxReportLatencyUs = 0` to prevent FIFO batching delays.
     * - Fallback: lightweight [Sensor.TYPE_ACCELEROMETER] peak detector that
     *   activates automatically if the hardware step detector has been silent
     *   for > 1.5 s (common when holding a phone flat in front of the chest
     *   while walking indoors on Xiaomi/HyperOS). Whenever hardware steps fire,
     *   fallback is suppressed to prevent double counting.
     */
    private inner class StepDetectorStreamHandler :
        ManagedSensorStreamHandler,
        SensorEventListener {

        private var eventSink: EventChannel.EventSink? = null
        private var isRegistered = false
        private var lastHardwareStepNs: Long = 0L
        private var lastEmittedStepNs: Long = 0L

        // Low-pass gravity estimate and hysteresis peak state for accel fallback.
        private var gravityInitialized = false
        private var gx = 0.0
        private var gy = 0.0
        private var gz = 0.0
        private var wasAbovePeak = false

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            unregister()
            eventSink = events
            registerIfListening()
        }

        override fun onCancel(arguments: Any?) {
            unregister()
            eventSink = null
        }

        override fun registerIfListening() {
            val sink = eventSink ?: return
            if (isRegistered) return

            val hwStep = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
            val accel = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (hwStep == null && accel == null) {
                sink.error(
                    "SENSOR_UNAVAILABLE",
                    "Neither TYPE_STEP_DETECTOR nor TYPE_ACCELEROMETER is available.",
                    null,
                )
                return
            }

            gravityInitialized = false
            wasAbovePeak = false
            var anyRegistered = false
            if (hwStep != null) {
                anyRegistered = sensorManager.registerListener(
                    this,
                    hwStep,
                    SensorManager.SENSOR_DELAY_UI,
                    0,
                ) || anyRegistered
            }
            if (accel != null) {
                anyRegistered = sensorManager.registerListener(
                    this,
                    accel,
                    SensorManager.SENSOR_DELAY_GAME,
                    0,
                ) || anyRegistered
            }
            if (!anyRegistered) {
                sink.error(
                    "SENSOR_REGISTER_FAILED",
                    "Failed to register step detector listeners.",
                    null,
                )
                return
            }
            isRegistered = true
        }

        override fun unregister() {
            if (!isRegistered) return
            sensorManager.unregisterListener(this)
            isRegistered = false
            gravityInitialized = false
            wasAbovePeak = false
        }

        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null) return
            val sink = eventSink ?: return
            val ts = event.timestamp

            when (event.sensor.type) {
                Sensor.TYPE_STEP_DETECTOR -> {
                    lastHardwareStepNs = ts
                    if (ts - lastEmittedStepNs >= MIN_STEP_INTERVAL_NS) {
                        lastEmittedStepNs = ts
                        sink.success(
                            mapOf(
                                "timestampNs" to ts,
                                "value" to (event.values.firstOrNull()?.toDouble() ?: 1.0),
                                "source" to "detector",
                            ),
                        )
                    }
                }
                Sensor.TYPE_ACCELEROMETER -> {
                    val ax = event.values.getOrElse(0) { 0f }.toDouble()
                    val ay = event.values.getOrElse(1) { 0f }.toDouble()
                    val az = event.values.getOrElse(2) { 0f }.toDouble()
                    if (!gravityInitialized) {
                        gx = ax
                        gy = ay
                        gz = az
                        gravityInitialized = true
                        return
                    }
                    val alpha = 0.85
                    gx = alpha * gx + (1.0 - alpha) * ax
                    gy = alpha * gy + (1.0 - alpha) * ay
                    gz = alpha * gz + (1.0 - alpha) * az

                    val lx = ax - gx
                    val ly = ay - gy
                    val lz = az - gz
                    val linearMag = sqrt(lx * lx + ly * ly + lz * lz)

                    // Suppress fallback while hardware step detector is actively firing.
                    val hwActiveRecently =
                        lastHardwareStepNs > 0L && (ts - lastHardwareStepNs) < HW_SUPPRESS_NS
                    if (hwActiveRecently) {
                        wasAbovePeak = false
                        return
                    }

                    if (!wasAbovePeak && linearMag >= ACCEL_STEP_HIGH_THRESHOLD) {
                        wasAbovePeak = true
                        if (ts - lastEmittedStepNs >= MIN_STEP_INTERVAL_NS) {
                            lastEmittedStepNs = ts
                            sink.success(
                                mapOf(
                                    "timestampNs" to ts,
                                    "value" to 1.0,
                                    "source" to "accelerometer",
                                ),
                            )
                        }
                    } else if (wasAbovePeak && linearMag <= ACCEL_STEP_LOW_THRESHOLD) {
                        wasAbovePeak = false
                    }
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            // No-op.
        }
    }

    private inner class SensorStreamHandler(
        private val sensorType: Int,
        private val samplingPeriodUs: Int,
        private val mapper: (SensorEvent) -> Map<String, Any>,
    ) : ManagedSensorStreamHandler, SensorEventListener {

        private var eventSink: EventChannel.EventSink? = null
        private var isRegistered = false

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            unregister()
            eventSink = events
            registerIfListening()
        }

        override fun onCancel(arguments: Any?) {
            unregister()
            eventSink = null
        }

        override fun registerIfListening() {
            val sink = eventSink ?: return
            if (isRegistered) return

            val sensor = sensorManager.getDefaultSensor(sensorType)
            if (sensor == null) {
                sink.error(
                    "SENSOR_UNAVAILABLE",
                    "Hardware sensor type $sensorType is unavailable on this device.",
                    null,
                )
                return
            }

            val registered = sensorManager.registerListener(this, sensor, samplingPeriodUs)
            if (!registered) {
                sink.error(
                    "SENSOR_REGISTER_FAILED",
                    "Failed to register listener for sensor type $sensorType.",
                    null,
                )
                return
            }
            isRegistered = true
        }

        override fun unregister() {
            if (!isRegistered) return
            sensorManager.unregisterListener(this)
            isRegistered = false
        }

        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null) return
            eventSink?.success(mapper(event))
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            // Accuracy is included directly on readings where relevant.
        }
    }

    companion object {
        private const val MIN_STEP_INTERVAL_NS = 330_000_000L // 330 ms
        private const val HW_SUPPRESS_NS = 1_500_000_000L // 1.5 s
        private const val ACCEL_STEP_HIGH_THRESHOLD = 1.25 // m/s^2 linear accel peak
        private const val ACCEL_STEP_LOW_THRESHOLD = 0.55 // m/s^2 hysteresis reset
        private const val CHANNEL_CONTROL = "com.fauzan.navbuilding/sensors/control"
        private const val CHANNEL_STEP_DETECTOR = "com.fauzan.navbuilding/sensors/step_detector"
        private const val CHANNEL_GAME_ROTATION_VECTOR =
            "com.fauzan.navbuilding/sensors/game_rotation_vector"
        private const val CHANNEL_ROTATION_VECTOR = "com.fauzan.navbuilding/sensors/rotation_vector"
        private const val CHANNEL_PRESSURE = "com.fauzan.navbuilding/sensors/pressure"
        private const val CHANNEL_ACCELEROMETER = "com.fauzan.navbuilding/sensors/accelerometer"
        private const val CHANNEL_MAGNETIC_FIELD = "com.fauzan.navbuilding/sensors/magnetic_field"
    }
}
