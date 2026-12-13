package com.posecam.app.pose

import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseDetector
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Runs on-device pose detection (ML Kit, bundled model, no network) on the camera's small
 * YUV analysis stream. Frames are copied to NV21 and released at once, so the camera never
 * waits for the detector; while a frame is being detected newer ones are dropped.
 *
 * Results go to [emit] as packed landmarks ([PoseMath.pack]) in the upright, unmirrored
 * frame, which is the same space as PoseCam's preview. `null` means "no person found".
 */
class LivePoseAnalyzer(private val emit: (landmarks: DoubleArray?) -> Unit) {
    private val thread = HandlerThread("PoseCamAnalysis").apply { start() }
    val handler = Handler(thread.looper)
    private val executor = Executor { handler.post(it) }
    private val busy = AtomicBoolean(false)
    private val session = AtomicInteger(0)
    private var detector: PoseDetector? = null
    private var buffer = ByteArray(0)
    private var lastStartMs = 0L
    @Volatile private var loggedSession = -1
    private var loggedResultSession = -1

    /** Detection runs only while Flutter has a reference pose to compare against. */
    @Volatile var enabled = false

    /** Called when the camera session (and its analysis reader) changes; drops stale results. */
    fun newSession() {
        session.incrementAndGet()
    }

    /** ImageReader listener body; runs on [handler]. [rotation] = clockwise degrees to upright. */
    fun onImageAvailable(reader: ImageReader, rotation: Int) {
        val image = try {
            reader.acquireLatestImage()
        } catch (e: IllegalStateException) {
            null // reader closed
        } ?: return
        if (loggedSession != session.get()) {
            loggedSession = session.get()
            Log.i(TAG, "Analysis frames arriving: ${image.width}x${image.height} format=${image.format} rotation=$rotation enabled=$enabled")
        }
        val now = SystemClock.elapsedRealtime()
        if (!enabled || busy.get() || now - lastStartMs < MIN_INTERVAL_MS) {
            image.close()
            return
        }
        val w = image.width
        val h = image.height
        try {
            val size = w * h * 3 / 2
            if (buffer.size != size) buffer = ByteArray(size)
            val p = image.planes
            PoseMath.yuv420ToNv21(
                w, h, p[0].buffer, p[0].rowStride,
                p[1].buffer, p[2].buffer, p[1].rowStride, p[1].pixelStride, buffer,
            )
        } catch (e: Exception) {
            Log.w(TAG, "Could not read analysis frame", e)
            return
        } finally {
            image.close()
        }
        lastStartMs = now
        busy.set(true)
        val token = session.get()
        val frame = PoseMath.uprightSize(w, h, rotation)
        val input = InputImage.fromByteArray(buffer, w, h, rotation, InputImage.IMAGE_FORMAT_NV21)
        val d = detector ?: PoseDetection.getClient(
            PoseDetectorOptions.Builder().setDetectorMode(PoseDetectorOptions.STREAM_MODE).build(),
        ).also { detector = it }
        d.process(input)
            .addOnSuccessListener(executor) { pose ->
                val points = pose.allPoseLandmarks
                if (loggedResultSession != token) {
                    loggedResultSession = token
                    Log.i(TAG, "First pose result: ${points.size} landmarks in ${SystemClock.elapsedRealtime() - now} ms")
                }
                if (token != session.get() || !enabled) return@addOnSuccessListener
                emit(
                    if (points.size < PoseMath.LANDMARKS) null
                    else PoseMath.pack(points.map { Triple(it.position.x, it.position.y, it.inFrameLikelihood) }, frame),
                )
            }
            .addOnFailureListener(executor) { Log.w(TAG, "Pose detection failed", it) }
            .addOnCompleteListener(executor) { busy.set(false) }
    }

    fun dispose() {
        enabled = false
        handler.post {
            detector?.close()
            detector = null
            thread.quitSafely()
        }
    }

    companion object {
        private const val TAG = "PoseCam/Pose"

        /** At most ~15 detections per second: smooth enough to follow, kind to the battery. */
        private const val MIN_INTERVAL_MS = 66L
    }
}
