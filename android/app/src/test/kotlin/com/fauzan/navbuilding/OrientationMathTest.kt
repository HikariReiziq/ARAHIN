package com.fauzan.navbuilding

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

class OrientationMathTest {
    private fun assertAngleEquals(expectedDeg: Double, actualDeg: Double, tolDeg: Double = 0.05) {
        var diff = (actualDeg - expectedDeg + 180.0) % 360.0
        if (diff < 0.0) diff += 360.0
        diff -= 180.0
        assertTrue(
            "Expected $expectedDeg° (±$tolDeg°), got $actualDeg° (diff=$diff°)",
            abs(diff) <= tolDeg,
        )
    }
    /**
     * Builds a unit quaternion for a flat phone (screen facing up) rotated by
     * [clockwiseDeg] clockwise around the vertical +Z world axis when looking down.
     *
     * Right-hand rule around +Z: clockwise = negative angle around +Z.
     */
    private fun flatPhoneQuaternion(clockwiseDeg: Double): FloatArray {
        val radAroundZ = -clockwiseDeg * PI / 180.0
        val half = radAroundZ / 2.0
        return floatArrayOf(
            0f,
            0f,
            sin(half).toFloat(),
            cos(half).toFloat(),
        )
    }

    @Test
    fun flatPortraitRotationProducesClockwisePositiveYaw() {
        val expectedPairs = listOf(
            0.0 to 0.0,
            90.0 to 90.0,
            180.0 to 180.0,
            270.0 to 270.0,
            359.0 to 359.0,
        )
        for ((cwDeg, expectedYaw) in expectedPairs) {
            val q = flatPhoneQuaternion(cwDeg)
            val r = OrientationMath.rotationMatrixFromVector(q)
            val remapped = OrientationMath.remapRotationMatrixForDisplay(
                r,
                OrientationMath.ROTATION_0,
            )
            val (yaw, pitch, roll) = OrientationMath.extractOrientationDeg(remapped)
            assertEquals("cwDeg=$cwDeg", expectedYaw, yaw, 0.05)
            assertEquals(0.0, pitch, 0.05)
            assertEquals(0.0, roll, 0.05)
        }
    }

    @Test
    fun displayRotationRemappingKeepsScreenTopEdgeAsFacingDirection() {
        // Rotate device 90 deg CCW (i.e. 270 deg CW): natural top (+Y_dev) points West (270 deg),
        // while natural right (+X_dev, which is now the TOP edge in ROTATION_90) points North (0 deg).
        val qDeviceRotated90Ccw = flatPhoneQuaternion(270.0)
        val r = OrientationMath.rotationMatrixFromVector(qDeviceRotated90Ccw)
        val remapped90 = OrientationMath.remapRotationMatrixForDisplay(
            r,
            OrientationMath.ROTATION_90,
        )
        val (yaw90, _, _) = OrientationMath.extractOrientationDeg(remapped90)
        assertAngleEquals(0.0, yaw90)

        // Rotate device 180 deg: natural bottom (-Y_dev, now screen top in ROTATION_180) points North (0 deg).
        val qDeviceRotated180 = flatPhoneQuaternion(180.0)
        val r180 = OrientationMath.rotationMatrixFromVector(qDeviceRotated180)
        val remapped180 = OrientationMath.remapRotationMatrixForDisplay(
            r180,
            OrientationMath.ROTATION_180,
        )
        val (yaw180, _, _) = OrientationMath.extractOrientationDeg(remapped180)
        assertAngleEquals(0.0, yaw180)

        // Rotate device 90 deg CW: natural left (-X_dev, now screen top in ROTATION_270) points North (0 deg).
        val qDeviceRotated90Cw = flatPhoneQuaternion(90.0)
        val r270 = OrientationMath.rotationMatrixFromVector(qDeviceRotated90Cw)
        val remapped270 = OrientationMath.remapRotationMatrixForDisplay(
            r270,
            OrientationMath.ROTATION_270,
        )
        val (yaw270, _, _) = OrientationMath.extractOrientationDeg(remapped270)
        assertAngleEquals(0.0, yaw270)
    }

    @Test
    fun turning180DegreesFromCalibratedHeadingAlwaysProduces180DegreeDelta() {
        // Arbitrary Game Rotation Vector origin (e.g. facing +X reads yaw=137 deg).
        val qStart = flatPhoneQuaternion(137.0)
        val qOpposite = flatPhoneQuaternion(137.0 + 180.0)

        val (yawStart, _, _) = OrientationMath.extractOrientationDeg(
            OrientationMath.rotationMatrixFromVector(qStart),
        )
        val (yawOpp, _, _) = OrientationMath.extractOrientationDeg(
            OrientationMath.rotationMatrixFromVector(qOpposite),
        )

        assertEquals(137.0, yawStart, 0.05)
        assertEquals(317.0, yawOpp, 0.05)
    }
}
