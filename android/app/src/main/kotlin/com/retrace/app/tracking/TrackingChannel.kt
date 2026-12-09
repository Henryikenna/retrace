package com.retrace.app.tracking

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

private class TrackingException(val code: String, override val message: String) : Exception(message)

/**
 * The bridge between Flutter and the native recording engine.
 *
 * Method channel `com.retrace.app/tracking`: commands and database reads.
 * Event channel `com.retrace.app/tracking_events`: live fixes from the service.
 */
class TrackingChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val context: Context = activity.applicationContext
    private val database = TrailDatabase.get(context)
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    fun dispose() {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        TrackingEvents.detach(eventSink)
        eventSink = null
        pendingPermissionResult = null
        executor.shutdown()
    }

    // region EventChannel.StreamHandler

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        eventSink = events
        TrackingEvents.attach(events)
    }

    override fun onCancel(arguments: Any?) {
        TrackingEvents.detach(eventSink)
        eventSink = null
    }

    // endregion

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDeviceStatus" -> result.success(deviceStatus(afterRequest = false))
            "requestPermissions" -> requestPermissions(result)
            "openLocationSettings" -> {
                openSettings(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                result.success(null)
            }
            "openAppSettings" -> {
                openSettings(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", context.packageName, null),
                    ),
                )
                result.success(null)
            }
            "getActiveTrail" -> background(result) {
                database.findActiveTrail()?.let { database.trailSnapshot(it.id) }
            }
            "getTrail" -> {
                val trailId = call.trailId()
                background(result) { database.trailSnapshot(trailId) }
            }
            "getPoints" -> {
                val trailId = call.trailId()
                val acceptedOnly = call.argument<Boolean>("acceptedOnly") ?: true
                background(result) {
                    database.getPoints(trailId, acceptedOnly).map { it.toMap() }
                }
            }
            "startTrail" -> {
                val name = call.argument<String>("name")?.trim().orEmpty()
                    .ifEmpty { DEFAULT_TRAIL_NAME }
                background(result) { startTrail(name) }
            }
            "pauseTrail" -> {
                val trailId = call.trailId()
                background(result) { pauseTrail(trailId) }
            }
            "resumeTrail" -> {
                val trailId = call.trailId()
                background(result) { resumeTrail(trailId) }
            }
            "beginReturn" -> {
                val trailId = call.trailId()
                background(result) { beginReturn(trailId) }
            }
            "cancelReturn" -> {
                val trailId = call.trailId()
                background(result) {
                    requireActiveTrail(trailId)
                    database.cancelReturn(trailId)
                    snapshot(trailId)
                }
            }
            "stopTrail" -> {
                val trailId = call.trailId()
                background(result) { stopTrail(trailId) }
            }
            "ensureTracking" -> {
                val trailId = call.trailId()
                background(result) { ensureTracking(trailId) }
            }
            "listCompletedTrails" -> background(result) {
                database.completedTrailIds().mapNotNull { id ->
                    database.trailSnapshot(id)?.plus("landmarkCount" to database.landmarkCount(id))
                }
            }
            "deleteTrail" -> {
                val trailId = call.trailId()
                background(result) {
                    deleteCompletedTrail(trailId)
                    null
                }
            }
            "getLandmarks" -> {
                val trailId = call.trailId()
                background(result) { database.getLandmarks(trailId).map { it.toMap() } }
            }
            "addLandmark" -> {
                val trailId = call.trailId()
                val note = call.argument<String>("note")?.trim()?.ifEmpty { null }
                val latitude = call.argument<Double>("latitude")
                val longitude = call.argument<Double>("longitude")
                val accuracy = call.argument<Double>("accuracy")
                background(result) { addLandmark(trailId, note, latitude, longitude, accuracy) }
            }
            "deleteLandmark" -> {
                val trailId = call.trailId()
                val landmarkId = call.argument<String>("landmarkId")
                    ?: throw IllegalArgumentException("landmarkId is required")
                background(result) {
                    requireActiveTrail(trailId)
                    database.deleteLandmark(trailId, landmarkId)
                    null
                }
            }
            else -> result.notImplemented()
        }
    }

    // region Trail commands (run on the executor)

    private fun startTrail(name: String): Map<String, Any?> {
        requireReadyToTrack()
        if (database.findActiveTrail() != null) {
            throw TrackingException("trail_active", "Finish your current trail before starting a new one.")
        }
        val trailId = UUID.randomUUID().toString()
        database.createTrail(trailId, name, System.currentTimeMillis())
        try {
            TrackingService.start(context, trailId)
        } catch (e: Exception) {
            database.deleteTrail(trailId)
            throw serviceStartFailure(e)
        }
        return snapshot(trailId)
    }

    private fun pauseTrail(trailId: String): Map<String, Any?> {
        val trail = requireActiveTrail(trailId)
        if (trail.status == TrailDatabase.STATUS_RECORDING) {
            TrackingService.stop(context)
            database.setStatus(trailId, TrailDatabase.STATUS_PAUSED)
        }
        return snapshot(trailId)
    }

    private fun resumeTrail(trailId: String): Map<String, Any?> {
        requireActiveTrail(trailId)
        startRecording(trailId)
        return snapshot(trailId)
    }

    private fun beginReturn(trailId: String): Map<String, Any?> {
        requireActiveTrail(trailId)
        // Navigation needs live fixes, so make sure recording is running.
        startRecording(trailId)
        database.beginReturn(trailId, System.currentTimeMillis())
        return snapshot(trailId)
    }

    private fun stopTrail(trailId: String): Map<String, Any?> {
        requireActiveTrail(trailId)
        TrackingService.stop(context)
        database.completeTrail(trailId, System.currentTimeMillis())
        return snapshot(trailId)
    }

    /**
     * Restarts recording after the app process was killed, if the trail is
     * still meant to be recording. Pauses it instead if that's impossible.
     */
    private fun ensureTracking(trailId: String): Map<String, Any?> {
        val trail = database.getTrail(trailId)
            ?: throw TrackingException("trail_not_found", "That trail no longer exists.")
        if (trail.status == TrailDatabase.STATUS_RECORDING &&
            TrackingService.runningTrailId != trailId
        ) {
            if (hasFineLocation() && isLocationEnabled()) {
                try {
                    TrackingService.start(context, trailId)
                } catch (e: Exception) {
                    Log.w(TAG, "Could not restart tracking", e)
                    database.setStatus(trailId, TrailDatabase.STATUS_PAUSED)
                }
            } else {
                database.setStatus(trailId, TrailDatabase.STATUS_PAUSED)
            }
        }
        return snapshot(trailId)
    }

    /** Only ended trails can be deleted. Deleting one that is already gone does nothing. */
    private fun deleteCompletedTrail(trailId: String) {
        val trail = database.getTrail(trailId) ?: return
        if (trail.status != TrailDatabase.STATUS_COMPLETED) {
            throw TrackingException("trail_active", "End this trail before deleting it.")
        }
        database.deleteTrail(trailId)
    }

    /** The position comes from Flutter: the fix the user saw when they tapped. */
    private fun addLandmark(
        trailId: String,
        note: String?,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?,
    ): Map<String, Any?> {
        requireActiveTrail(trailId)
        if (latitude == null || longitude == null ||
            !latitude.isFinite() || !longitude.isFinite() ||
            latitude !in -90.0..90.0 || longitude !in -180.0..180.0
        ) {
            throw TrackingException("invalid_position", "That position isn't valid. Try again.")
        }
        val validAccuracy = accuracy?.takeIf { it.isFinite() && it >= 0 }
        return database.addLandmark(
            id = UUID.randomUUID().toString(),
            trailId = trailId,
            note = note,
            latitude = latitude,
            longitude = longitude,
            accuracy = validAccuracy,
            now = System.currentTimeMillis(),
        ).toMap()
    }

    /** Sets the trail to recording and starts the service; reverts on failure. */
    private fun startRecording(trailId: String) {
        val trail = requireActiveTrail(trailId)
        if (trail.status == TrailDatabase.STATUS_RECORDING &&
            TrackingService.runningTrailId == trailId
        ) {
            return
        }
        requireReadyToTrack()
        database.setStatus(trailId, TrailDatabase.STATUS_RECORDING)
        try {
            TrackingService.start(context, trailId)
        } catch (e: Exception) {
            database.setStatus(trailId, TrailDatabase.STATUS_PAUSED)
            throw serviceStartFailure(e)
        }
    }

    private fun requireActiveTrail(trailId: String): TrailRow {
        val trail = database.getTrail(trailId)
            ?: throw TrackingException("trail_not_found", "That trail no longer exists.")
        if (trail.status == TrailDatabase.STATUS_COMPLETED) {
            throw TrackingException("trail_completed", "That trail has already ended.")
        }
        return trail
    }

    private fun requireReadyToTrack() {
        if (!hasFineLocation()) {
            throw TrackingException("permission_denied", "Retrace needs precise location access to record your trail.")
        }
        if (!isLocationEnabled()) {
            throw TrackingException("location_disabled", "Turn on location to record your trail.")
        }
    }

    private fun snapshot(trailId: String): Map<String, Any?> =
        database.trailSnapshot(trailId)
            ?: throw TrackingException("trail_not_found", "That trail no longer exists.")

    private fun serviceStartFailure(e: Exception): TrackingException {
        Log.e(TAG, "Could not start the tracking service", e)
        return TrackingException("service_start_failed", "Couldn't start recording. Open Retrace and try again.")
    }

    // endregion

    // region Permissions and device state

    private fun requestPermissions(result: MethodChannel.Result) {
        if (pendingPermissionResult != null) {
            result.error("permission_request_in_progress", "A permission request is already showing.", null)
            return
        }
        val permissions = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions += Manifest.permission.POST_NOTIFICATIONS
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(activity, permissions.toTypedArray(), PERMISSION_REQUEST_CODE)
    }

    /** Called by MainActivity. */
    fun onRequestPermissionsResult(requestCode: Int) {
        if (requestCode != PERMISSION_REQUEST_CODE) return
        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        result.success(deviceStatus(afterRequest = true))
    }

    private fun deviceStatus(afterRequest: Boolean): Map<String, Any?> {
        val permission = when {
            hasFineLocation() -> "granted"
            isGranted(Manifest.permission.ACCESS_COARSE_LOCATION) -> "approximate"
            // Right after a denial, no rationale means Android won't ask again.
            afterRequest && !ActivityCompat.shouldShowRequestPermissionRationale(
                activity, Manifest.permission.ACCESS_FINE_LOCATION,
            ) -> "permanentlyDenied"
            else -> "denied"
        }
        return mapOf(
            "permission" to permission,
            "locationEnabled" to isLocationEnabled(),
            "notificationsEnabled" to NotificationManagerCompat.from(context).areNotificationsEnabled(),
        )
    }

    private fun hasFineLocation() = isGranted(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun isGranted(permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun isLocationEnabled(): Boolean {
        val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return LocationManagerCompat.isLocationEnabled(manager)
    }

    private fun openSettings(intent: Intent) {
        try {
            activity.startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "No settings screen for ${intent.action}", e)
        }
    }

    // endregion

    private fun MethodCall.trailId(): String =
        argument<String>("trailId") ?: throw IllegalArgumentException("trailId is required")

    /** Runs [block] off the main thread and replies on the main thread. */
    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: TrackingException) {
                mainHandler.post { result.error(e.code, e.message, null) }
            } catch (e: Exception) {
                Log.e(TAG, "Tracking call failed", e)
                mainHandler.post { result.error("internal", e.message ?: e.toString(), null) }
            }
        }
    }

    companion object {
        private const val TAG = "RetraceChannel"
        private const val METHOD_CHANNEL = "com.retrace.app/tracking"
        private const val EVENT_CHANNEL = "com.retrace.app/tracking_events"
        private const val PERMISSION_REQUEST_CODE = 4107
        private const val DEFAULT_TRAIL_NAME = "Starting point"
    }
}
