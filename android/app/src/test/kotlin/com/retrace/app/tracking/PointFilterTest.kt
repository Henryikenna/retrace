package com.retrace.app.tracking

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PointFilterTest {
    // ~1.11 m per 0.00001° of latitude.
    private fun fix(latOffsetMeters: Double, seconds: Long, accuracy: Double? = 5.0) =
        Fix(6.5 + latOffsetMeters / 111_195.0, 3.35, accuracy, seconds * 1000)

    @Test
    fun acceptsTheFirstAccurateFix() {
        val decision = PointFilter().evaluate(fix(0.0, 0))
        assertTrue(decision.accepted)
        assertNull(decision.reason)
        assertEquals(0.0, decision.distanceMeters, 0.0)
    }

    @Test
    fun rejectsFixesWithoutOrWithPoorAccuracy() {
        val filter = PointFilter()
        assertEquals(PointFilter.REASON_NO_ACCURACY, filter.evaluate(fix(0.0, 0, accuracy = null)).reason)
        assertEquals(PointFilter.REASON_LOW_ACCURACY, filter.evaluate(fix(0.0, 0, accuracy = 40.0)).reason)
    }

    @Test
    fun rejectsMovementSmallerThanTheNoiseThreshold() {
        val filter = PointFilter()
        filter.evaluate(fix(0.0, 0))
        assertEquals(PointFilter.REASON_TOO_CLOSE, filter.evaluate(fix(3.0, 5)).reason)
        // 8 m is real movement at 5 m accuracy...
        assertTrue(filter.evaluate(fix(8.0, 10)).accepted)
        // ...but noise at 20 m accuracy (threshold 10 m).
        assertEquals(PointFilter.REASON_TOO_CLOSE, filter.evaluate(fix(16.0, 15, accuracy = 20.0)).reason)
    }

    @Test
    fun reportsDistanceFromTheLastAcceptedFix() {
        val filter = PointFilter()
        filter.evaluate(fix(0.0, 0))
        val decision = filter.evaluate(fix(10.0, 5))
        assertTrue(decision.accepted)
        assertEquals(10.0, decision.distanceMeters, 0.05)
    }

    @Test
    fun rejectsOutOfOrderFixes() {
        val filter = PointFilter()
        filter.evaluate(fix(0.0, 10))
        assertEquals(PointFilter.REASON_OUT_OF_ORDER, filter.evaluate(fix(20.0, 10)).reason)
        assertEquals(PointFilter.REASON_OUT_OF_ORDER, filter.evaluate(fix(20.0, 5)).reason)
    }

    @Test
    fun rejectsJumpsUntilTheyPersist() {
        val filter = PointFilter()
        filter.evaluate(fix(0.0, 0))
        // 300 m in 5 s is far beyond walking speed.
        assertEquals(PointFilter.REASON_JUMP, filter.evaluate(fix(300.0, 5)).reason)
        assertEquals(PointFilter.REASON_JUMP, filter.evaluate(fix(305.0, 10)).reason)
        // The third consecutive jump is accepted: the user really is over there.
        val third = filter.evaluate(fix(310.0, 15))
        assertTrue(third.accepted)
        // Subsequent fixes are measured from the new position.
        assertTrue(filter.evaluate(fix(320.0, 20)).accepted)
    }

    @Test
    fun aSingleSpikeDoesNotDisturbTheTrail() {
        val filter = PointFilter()
        filter.evaluate(fix(0.0, 0))
        assertFalse(filter.evaluate(fix(400.0, 5)).accepted)
        val next = filter.evaluate(fix(8.0, 10))
        assertTrue(next.accepted)
        assertEquals(8.0, next.distanceMeters, 0.05)
    }

    @Test
    fun resumesFromAPreviouslyAcceptedFix() {
        val filter = PointFilter(lastAccepted = fix(0.0, 0))
        assertEquals(PointFilter.REASON_TOO_CLOSE, filter.evaluate(fix(2.0, 60)).reason)
        assertTrue(filter.evaluate(fix(50.0, 120)).accepted)
    }
}
