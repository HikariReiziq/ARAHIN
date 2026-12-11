package com.fauzan.navbuilding

import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.sqrt

/**
 * Pure Kotlin orientation math matching Android [android.hardware.SensorManager]
 * conventions for flat-phone navigation (screen facing up, top edge = facing direction).
 *
 * Conventions:
 * - Device natural frame (`ROTATION_0`): +X right, +Y top edge, +Z out of screen.
 * - [remapRotationMatrixForDisplay] aligns +Y to the current screen top edge for
 *   `ROTATION_0` (0), `ROTATION_90` (1), `ROTATION_180` (2), and `ROTATION_270` (3),
 *   matching `SensorManager.remapCoordinateSystem` semantics.
 * - [extractOrientationDeg] returns `(yawDeg, pitchDeg, rollDeg)` where `yawDeg` is
 *   clockwise-positive in `[0.0, 360.0)` when looking down at the screen.
 */
object OrientationMath {
    const val ROTATION_0 = 0
    const val ROTATION_90 = 1
    const val ROTATION_180 = 2
    const val ROTATION_270 = 3

    /**
     * Converts a rotation vector `[x, y, z]` or `[x, y, z, w]` into a 3x3 row-major
     * rotation matrix (identical to `SensorManager.getRotationMatrixFromVector`).
     */
    fun rotationMatrixFromVector(rotationVector: FloatArray): FloatArray {
        val q1 = rotationVector.getOrElse(0) { 0f }
        val q2 = rotationVector.getOrElse(1) { 0f }
        val q3 = rotationVector.getOrElse(2) { 0f }
        val q0 = if (rotationVector.size >= 4) {
            rotationVector[3]
        } else {
            val t = 1f - q1 * q1 - q2 * q2 - q3 * q3
            if (t > 0f) sqrt(t) else 0f
        }

        val sqQ1 = 2f * q1 * q1
        val sqQ2 = 2f * q2 * q2
        val sqQ3 = 2f * q3 * q3
        val q1Q2 = 2f * q1 * q2
        val q3Q0 = 2f * q3 * q0
        val q1Q3 = 2f * q1 * q3
        val q2Q0 = 2f * q2 * q0
        val q2Q3 = 2f * q2 * q3
        val q1Q0 = 2f * q1 * q0

        return floatArrayOf(
            1f - sqQ2 - sqQ3, q1Q2 - q3Q0, q1Q3 + q2Q0,
            q1Q2 + q3Q0, 1f - sqQ1 - sqQ3, q2Q3 - q1Q0,
            q1Q3 - q2Q0, q2Q3 + q1Q0, 1f - sqQ1 - sqQ2,
        )
    }

    /**
     * Remaps a 3x3 row-major rotation matrix from natural device axes to the
     * current display orientation so column 1 (+Y) always points along the top
     * edge of the screen.
     */
    fun remapRotationMatrixForDisplay(
        inR: FloatArray,
        displayRotation: Int,
    ): FloatArray {
        require(inR.size >= 9) { "Rotation matrix must have at least 9 elements" }
        val out = FloatArray(9)
        for (row in 0..2) {
            val i = row * 3
            val c0 = inR[i]
            val c1 = inR[i + 1]
            val c2 = inR[i + 2]
            when (displayRotation) {
                ROTATION_90 -> {
                    // Device rotated 90 deg CCW: screen +X = -Y_dev, screen +Y = +X_dev
                    out[i] = -c1
                    out[i + 1] = c0
                    out[i + 2] = c2
                }
                ROTATION_180 -> {
                    // Device rotated 180 deg: screen +X = -X_dev, screen +Y = -Y_dev
                    out[i] = -c0
                    out[i + 1] = -c1
                    out[i + 2] = c2
                }
                ROTATION_270 -> {
                    // Device rotated 270 deg CCW (90 deg CW): screen +X = +Y_dev, screen +Y = -X_dev
                    out[i] = c1
                    out[i + 1] = -c0
                    out[i + 2] = c2
                }
                else -> {
                    out[i] = c0
                    out[i + 1] = c1
                    out[i + 2] = c2
                }
            }
        }
        return out
    }

    /**
     * Extracts `(yawDeg, pitchDeg, rollDeg)` from a 3x3 row-major rotation matrix
     * using the exact `SensorManager.getOrientation` equations:
     * - `azimuth = atan2(R[1], R[4])` (clockwise-positive around +Z)
     * - `pitch = asin(-R[7])`
     * - `roll = atan2(-R[6], R[8])`
     */
    fun extractOrientationDeg(rotationMatrix: FloatArray): Triple<Double, Double, Double> {
        require(rotationMatrix.size >= 9) { "Rotation matrix must have at least 9 elements" }
        val azimuthRad = atan2(rotationMatrix[1].toDouble(), rotationMatrix[4].toDouble())
        val pitchRad = asin((-rotationMatrix[7]).toDouble().coerceIn(-1.0, 1.0))
        val rollRad = atan2((-rotationMatrix[6]).toDouble(), rotationMatrix[8].toDouble())
        return Triple(
            normalizeDegrees(Math.toDegrees(azimuthRad)),
            Math.toDegrees(pitchRad),
            Math.toDegrees(rollRad),
        )
    }

    fun normalizeDegrees(deg: Double): Double {
        val mod = deg % 360.0
        val normalized = if (mod < 0.0) mod + 360.0 else mod
        return if (normalized >= 360.0 || normalized == 0.0) 0.0 else normalized
    }
}
