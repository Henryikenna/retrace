package com.retrace.app.tracking

import kotlin.math.max

/** A single location reading, reduced to what the filter needs. */
data class Fix(
    val latitude: Double,
    val longitude: Double,
    /** Horizontal accuracy radius in metres, or null when the device did not report one. */
    val accuracy: Double?,
    /** UTC time of the fix in milliseconds. */
    val timeMs: Long,
)

data class FilterDecision(
    val accepted: Boolean,
    /** Why the fix was rejected; null when accepted. */
    val reason: String?,
    /** Distance from the previously accepted fix; 0 when rejected or for the first fix. */
    val distanceMeters: Double,
) {
    companion object {
        fun accepted(distanceMeters: Double) = FilterDecision(true, null, distanceMeters)
        fun rejected(reason: String) = FilterDecision(false, reason, 0.0)
    }
}

/**
 * Decides which location fixes become part of the trail.
 *
 * Rejected fixes are still stored (flagged with a reason) so field tests can
 * diagnose GPS behaviour; only accepted fixes are drawn and navigated.
 *
 * The thresholds are the starting hypotheses from the technical plan and
 * must be tuned with real-world testing.
 */
class PointFilter(
    private val config: Config = Config(),
    lastAccepted: Fix? = null,
) {
    data class Config(
        /** Fixes less accurate than this are rejected. */
        val maxAccuracyMeters: Double = 25.0,
        /** Minimum movement before a new fix is accepted. */
        val minDistanceMeters: Double = 5.0,
        /**
         * Movement smaller than this fraction of the fix's accuracy radius is
         * treated as GPS noise, so a standing user doesn't draw a zig-zag.
         */
        val noiseFractionOfAccuracy: Double = 0.5,
        /** Implied speeds above this (after allowing for accuracy) are treated as GPS jumps. */
        val maxSpeedMetersPerSecond: Double = 10.0,
        /**
         * After this many consecutive jump rejections the fix is accepted anyway:
         * the user really did move that fast (or the previous fix was the bad one).
         */
        val jumpsBeforeAccepting: Int = 3,
    )

    private var last: Fix? = lastAccepted
    private var consecutiveJumps = 0

    fun evaluate(fix: Fix): FilterDecision {
        val accuracy = fix.accuracy ?: return FilterDecision.rejected(REASON_NO_ACCURACY)
        if (accuracy > config.maxAccuracyMeters) return FilterDecision.rejected(REASON_LOW_ACCURACY)

        val previous = last ?: return accept(fix, 0.0)

        val elapsedSeconds = (fix.timeMs - previous.timeMs) / 1000.0
        if (elapsedSeconds <= 0.0) return FilterDecision.rejected(REASON_OUT_OF_ORDER)

        val distance = GeoMath.distanceMeters(
            previous.latitude, previous.longitude, fix.latitude, fix.longitude,
        )
        val minimumMovement = max(
            config.minDistanceMeters,
            accuracy * config.noiseFractionOfAccuracy,
        )
        if (distance < minimumMovement) return FilterDecision.rejected(REASON_TOO_CLOSE)

        val uncertainty = accuracy + (previous.accuracy ?: 0.0)
        val impliedSpeed = max(0.0, distance - uncertainty) / elapsedSeconds
        if (impliedSpeed > config.maxSpeedMetersPerSecond) {
            consecutiveJumps += 1
            if (consecutiveJumps < config.jumpsBeforeAccepting) {
                return FilterDecision.rejected(REASON_JUMP)
            }
        }
        return accept(fix, distance)
    }

    private fun accept(fix: Fix, distance: Double): FilterDecision {
        last = fix
        consecutiveJumps = 0
        return FilterDecision.accepted(distance)
    }

    companion object {
        // Reason strings are stored in the database and read by Dart.
        const val REASON_NO_ACCURACY = "no_accuracy"
        const val REASON_LOW_ACCURACY = "low_accuracy"
        const val REASON_OUT_OF_ORDER = "out_of_order"
        const val REASON_TOO_CLOSE = "too_close"
        const val REASON_JUMP = "jump"
        const val REASON_STALE = "stale"
    }
}
