package com.posecam.app.camera

import android.content.Context
import android.view.OrientationEventListener

/**
 * Tracks the device's physical rotation (0/90/180/270, clockwise from natural orientation)
 * using the accelerometer, independent of the UI orientation. Used for JPEG_ORIENTATION and for
 * rotating camera control icons. Callbacks arrive on the main thread.
 */
class OrientationTracker(context: Context, private val onQuadrantChanged: (Int) -> Unit) {

    @Volatile
    var degrees: Int = 0
        private set

    private var enabled = false

    private val listener = object : OrientationEventListener(context) {
        override fun onOrientationChanged(orientation: Int) {
            if (orientation == ORIENTATION_UNKNOWN) return // flat on a table: keep last value
            val quadrant = CameraMath.roundToQuadrant(orientation)
            if (quadrant != degrees) {
                android.util.Log.d("PoseCam/Orientation", "device rotation $degrees -> $quadrant (raw $orientation)")
                degrees = quadrant
                onQuadrantChanged(quadrant)
            }
        }
    }

    fun enable() {
        if (enabled) return
        if (listener.canDetectOrientation()) listener.enable()
        enabled = true
    }

    fun disable() {
        if (!enabled) return
        listener.disable()
        enabled = false
    }
}
