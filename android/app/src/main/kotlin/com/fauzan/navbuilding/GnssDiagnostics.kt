package com.fauzan.navbuilding

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.GnssStatus
import android.location.LocationListener
import android.location.LocationManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

class GnssDiagnostics(private val context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val channel = EventChannel(messenger, "id.arahin.campus/gnss")
    private var sink: EventChannel.EventSink? = null
    private var resumed = false
    private var listening = false
    private val listener = object : LocationListener {
        override fun onLocationChanged(location: android.location.Location) {}
        override fun onProviderDisabled(provider: String) { sink?.success(null) }
        override fun onProviderEnabled(provider: String) {}
        @Deprecated("Legacy callback")
        override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
    }
    private val callback = object : GnssStatus.Callback() {
        override fun onStopped() { sink?.success(null) }
        override fun onSatelliteStatusChanged(status: GnssStatus) {
            val count = status.satelliteCount
            val samples = (0 until count).map { status.getCn0DbHz(it).toDouble() }.filter { it > 0 }
            sink?.success(mapOf("timeMs" to System.currentTimeMillis(), "visible" to count, "used" to (0 until count).count { status.usedInFix(it) },
                "cn0" to samples.takeIf { it.isNotEmpty() }?.average()))
        }
    }

    init { channel.setStreamHandler(this) }
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        sink = events
        start()
    }
    override fun onCancel(arguments: Any?) { stop(); sink = null }
    fun resume() { resumed = true; start() }
    fun pause() { resumed = false; stop() }
    fun dispose() { pause(); sink = null; channel.setStreamHandler(null) }

    @Suppress("MissingPermission", "DEPRECATION")
    private fun start() {
        if (!resumed || sink == null || listening) return
        if (context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            sink?.error("PRECISE_REQUIRED", "Izin lokasi presisi diperlukan", null)
            return
        }
        try {
            if (!manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                sink?.error("GPS_DISABLED", "GPS belum aktif", null)
                return
            }
            listening = manager.registerGnssStatusCallback(callback, Handler(Looper.getMainLooper()))
            if (listening) {
                manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, listener, Looper.getMainLooper())
            } else sink?.error("GNSS_UNAVAILABLE", "Status satelit tidak tersedia", null)
        } catch (_: RuntimeException) {
            stop()
            sink?.error("GNSS_UNAVAILABLE", "Status satelit tidak tersedia", null)
        }
    }
    private fun stop() {
        if (listening) {
            manager.unregisterGnssStatusCallback(callback)
            manager.removeUpdates(listener)
            listening = false
        }
    }
}
