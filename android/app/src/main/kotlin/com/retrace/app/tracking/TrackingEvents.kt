package com.retrace.app.tracking

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Forwards events from the tracking service to Flutter while a Flutter UI is
 * listening. Events emitted with no listener are dropped; the database stays
 * the source of truth and Flutter reloads from it when it reattaches.
 */
object TrackingEvents {
    private val mainHandler = Handler(Looper.getMainLooper())

    // Only read and written on the main thread.
    private var sink: EventChannel.EventSink? = null

    fun attach(eventSink: EventChannel.EventSink) {
        sink = eventSink
    }

    fun detach(eventSink: EventChannel.EventSink?) {
        if (eventSink == null || sink === eventSink) sink = null
    }

    /** Safe to call from any thread. */
    fun emit(event: Map<String, Any?>) {
        mainHandler.post { sink?.success(event) }
    }
}
