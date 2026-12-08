package com.retrace.app.tracking

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.os.Build
import android.os.HandlerThread
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.retrace.app.MainActivity
import com.retrace.app.R
import java.util.UUID

/**
 * Foreground service that records the active trail.
 *
 * It writes every fix straight to [TrailDatabase], so recording does not
 * depend on the Flutter UI being alive. It is started only from a user
 * action while the app is open (Android does not let a location foreground
 * service start from the background).
 */
class TrackingService : Service() {

    private lateinit var database: TrailDatabase
    private lateinit var locationClient: FusedLocationProviderClient

    private var workerThread: HandlerThread? = null

    @Volatile
    private var activeTrailId: String? = null

    @Volatile
    private var filter: PointFilter? = null

    // Only touched on the worker thread once tracking has begun.
    private var lastSequence = 0

    private val locationCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            for (location in result.locations) handleLocation(location)
        }

        override fun onLocationAvailability(availability: LocationAvailability) {
            val trailId = activeTrailId ?: return
            TrackingEvents.emit(
                mapOf(
                    "type" to "availability",
                    "trailId" to trailId,
                    "available" to availability.isLocationAvailable,
                ),
            )
        }
    }

    override fun onCreate() {
        super.onCreate()
        database = TrailDatabase.get(this)
        locationClient = LocationServices.getFusedLocationProviderClient(this)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // startForeground must be called promptly after startForegroundService().
        if (!enterForeground()) {
            shutDown("foreground_not_allowed")
            return START_NOT_STICKY
        }

        // A null intent means Android restarted the service after killing it.
        val requestedId = intent?.getStringExtra(EXTRA_TRAIL_ID)
        val trail = if (requestedId != null) {
            database.getTrail(requestedId)
        } else {
            database.findActiveTrail()
        }
        if (trail == null || trail.status != TrailDatabase.STATUS_RECORDING) {
            shutDown(null)
            return START_NOT_STICKY
        }
        if (!hasLocationPermission()) {
            database.setStatus(trail.id, TrailDatabase.STATUS_PAUSED)
            shutDown("permission_revoked")
            return START_NOT_STICKY
        }
        if (activeTrailId != trail.id) beginTracking(trail.id)
        return START_STICKY
    }

    override fun onDestroy() {
        stopLocationUpdates()
        activeTrailId = null
        filter = null
        runningTrailId = null
        workerThread?.quitSafely()
        workerThread = null
        super.onDestroy()
    }

    private fun enterForeground(): Boolean = try {
        createNotificationChannel()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        } else {
            0
        }
        ServiceCompat.startForeground(this, NOTIFICATION_ID, buildNotification(), type)
        true
    } catch (e: Exception) {
        // E.g. a restart while the app is in the background, or permission revoked.
        Log.w(TAG, "Could not enter the foreground", e)
        false
    }

    private fun shutDown(reason: String?) {
        stopLocationUpdates()
        activeTrailId = null
        filter = null
        runningTrailId = null
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
        if (reason != null) {
            TrackingEvents.emit(mapOf("type" to "stopped", "reason" to reason))
        }
    }

    private fun beginTracking(trailId: String) {
        stopLocationUpdates()

        val last = database.lastAcceptedPoint(trailId)
        lastSequence = database.lastSequence(trailId)
        filter = PointFilter(
            lastAccepted = last?.let { Fix(it.latitude, it.longitude, it.accuracy, it.recordedAt) },
        )
        activeTrailId = trailId
        runningTrailId = trailId

        val thread = workerThread ?: HandlerThread("RetraceTracking").also {
            it.start()
            workerThread = it
        }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, INTERVAL_MS)
            .setMinUpdateIntervalMillis(MIN_INTERVAL_MS)
            .build()
        try {
            locationClient.requestLocationUpdates(request, locationCallback, thread.looper)
        } catch (e: SecurityException) {
            Log.w(TAG, "Location permission missing", e)
            database.setStatus(trailId, TrailDatabase.STATUS_PAUSED)
            shutDown("permission_revoked")
        }
    }

    private fun stopLocationUpdates() {
        locationClient.removeLocationUpdates(locationCallback)
    }

    /** Runs on the worker thread. */
    private fun handleLocation(location: Location) {
        val trailId = activeTrailId ?: return
        val filter = filter ?: return

        val accuracy = if (location.hasAccuracy()) location.accuracy.toDouble() else null
        val ageMs = (SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos) / 1_000_000
        val decision = if (ageMs > MAX_FIX_AGE_MS) {
            FilterDecision.rejected(PointFilter.REASON_STALE)
        } else {
            filter.evaluate(Fix(location.latitude, location.longitude, accuracy, location.time))
        }

        val point = PointRow(
            id = UUID.randomUUID().toString(),
            trailId = trailId,
            sequence = lastSequence + 1,
            latitude = location.latitude,
            longitude = location.longitude,
            accuracy = accuracy,
            speed = if (location.hasSpeed()) location.speed.toDouble() else null,
            bearing = if (location.hasBearing()) location.bearing.toDouble() else null,
            recordedAt = location.time,
            accepted = decision.accepted,
            rejectReason = decision.reason,
        )
        val totalDistance = try {
            database.insertPoint(point, decision.distanceMeters)
        } catch (e: Exception) {
            Log.e(TAG, "Could not save location point", e)
            return
        }
        lastSequence = point.sequence

        TrackingEvents.emit(
            mapOf(
                "type" to "fix",
                "trailId" to trailId,
                "distanceMeters" to totalDistance,
                "point" to point.toMap(),
            ),
        )
    }

    private fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Trail recording",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Shown while Retrace is recording your trail."
            setShowBadge(false)
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun buildNotification() =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_trail)
            .setContentTitle("Recording your trail")
            .setContentText("Your way back is being saved. Tap to open Retrace.")
            .setContentIntent(
                PendingIntent.getActivity(
                    this,
                    0,
                    // Same intent as the launcher icon: brings the existing task forward.
                    Intent(this, MainActivity::class.java)
                        .setAction(Intent.ACTION_MAIN)
                        .addCategory(Intent.CATEGORY_LAUNCHER)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()

    companion object {
        private const val TAG = "RetraceTracking"
        private const val EXTRA_TRAIL_ID = "trailId"
        private const val CHANNEL_ID = "trail_recording"
        private const val NOTIFICATION_ID = 1001

        /** Target interval between fixes while recording (plan: 5–10 s). */
        private const val INTERVAL_MS = 5_000L
        private const val MIN_INTERVAL_MS = 2_000L

        /** Cached fixes older than this are stored but never accepted. */
        private const val MAX_FIX_AGE_MS = 30_000L

        /** The trail the running service is recording, or null when it isn't running. */
        @Volatile
        var runningTrailId: String? = null
            private set

        fun start(context: Context, trailId: String) {
            val intent = Intent(context, TrackingService::class.java)
                .putExtra(EXTRA_TRAIL_ID, trailId)
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TrackingService::class.java))
        }
    }
}
