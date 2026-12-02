package com.posecam.app.camera

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import com.posecam.app.media.MediaSaver
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.ByteArrayInputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit

/**
 * Owns the one CameraDevice + CameraCaptureSession PoseCam ever has open.
 *
 * Threading: every Camera2 object and every field marked "camera thread" is touched only on
 * [cameraThread]. Public methods are called on the main thread; results are delivered back on
 * the main thread. Flutter texture APIs are used on the main thread only.
 */
class CameraEngine(
    private val context: Context,
    private val textures: TextureRegistry,
    private val mediaSaver: MediaSaver,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    enum class State(val wire: String) {
        CLOSED("closed"), OPENING("opening"), PREVIEWING("previewing"), CAPTURING("capturing"), ERROR("error")
    }

    data class OpenConfig(val cameraId: String, val aspect: CaptureAspect)

    private data class SessionPlan(
        val config: OpenConfig,
        val caps: CameraCapabilities,
        val previewSize: Dim,
        val stillSize: Dim,
        val surface: Surface,
    )

    private val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val cameraThread = HandlerThread("PoseCamCamera").apply { start() }
    private val cameraHandler = Handler(cameraThread.looper)
    private val cameraExecutor = Executor { cameraHandler.post(it) }
    private val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val orientation = OrientationTracker(context) { sendEvent(mapOf("event" to "orientation", "degrees" to it)) }
    private val capabilityCache = HashMap<String, CameraCapabilities>()

    // ---- main thread ----
    private var surfaceProducer: TextureRegistry.SurfaceProducer? = null
    private var desiredConfig: OpenConfig? = null
    private var activityResumed = true
    private var surfaceValid = false

    // ---- camera thread ----
    private var state = State.CLOSED
    private var generation = 0
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var jpegReader: ImageReader? = null
    private var plan: SessionPlan? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var pendingOpen: ((Result<Map<String, Any?>>) -> Unit)? = null
    private var capture: PendingCapture? = null

    // ------------------------------------------------------------------ discovery

    fun cameraIds(): List<String> = try {
        cameraManager.cameraIdList.toList()
    } catch (e: CameraAccessException) {
        throw e.toCameraException()
    }

    fun capabilities(cameraId: String): CameraCapabilities = synchronized(capabilityCache) {
        capabilityCache.getOrPut(cameraId) {
            val characteristics = try {
                cameraManager.getCameraCharacteristics(cameraId)
            } catch (e: IllegalArgumentException) {
                throw CameraException(CameraErrorCode.CAMERA_NOT_FOUND, "Camera $cameraId does not exist", e)
            } catch (e: CameraAccessException) {
                throw e.toCameraException()
            }
            CameraCapabilities.from(cameraId, characteristics)
        }
    }

    // ------------------------------------------------------------------ open / close (main thread)

    fun open(config: OpenConfig, callback: (Result<Map<String, Any?>>) -> Unit) {
        if (!hasCameraPermission()) {
            callback(Result.failure(CameraException(CameraErrorCode.PERMISSION_DENIED, "Camera permission not granted")))
            return
        }
        val sessionPlan = try {
            buildPlan(config)
        } catch (e: CameraException) {
            callback(Result.failure(e))
            return
        }
        desiredConfig = config
        orientation.enable()
        cameraHandler.post { openInternal(sessionPlan, callback) }
    }

    fun close(callback: (Result<Unit>) -> Unit) {
        desiredConfig = null
        orientation.disable()
        cameraHandler.post {
            closeInternal("closed by app")
            mainHandler.post { callback(Result.success(Unit)) }
        }
    }

    fun capture(callback: (Result<Map<String, Any?>>) -> Unit) {
        val jpegOrientationDegrees = orientation.degrees
        cameraHandler.post { startCapture(jpegOrientationDegrees, callback) }
    }

    /** Activity lifecycle: the camera must be released whenever PoseCam is not in the foreground. */
    fun onActivityPaused() {
        activityResumed = false
        orientation.disable()
        if (desiredConfig != null) {
            cameraHandler.post { closeInternal("app paused") }
        }
    }

    fun onActivityResumed() {
        activityResumed = true
        reopenIfWanted()
    }

    fun dispose() {
        desiredConfig = null
        orientation.disable()
        runOnCameraThreadAndWait { closeInternal("engine disposed") }
        surfaceProducer?.release()
        surfaceProducer = null
        ioScope.cancel()
        cameraThread.quitSafely()
    }

    private fun reopenIfWanted() {
        val config = desiredConfig ?: return
        if (!activityResumed || !surfaceValid) return
        if (!hasCameraPermission()) {
            emitError(CameraException(CameraErrorCode.PERMISSION_DENIED, "Camera permission was revoked"))
            return
        }
        val sessionPlan = try {
            buildPlan(config)
        } catch (e: CameraException) {
            emitError(e)
            return
        }
        orientation.enable()
        cameraHandler.post {
            // Only reopen if nothing is open or opening; resume and surface-available can both fire.
            if (state == State.CLOSED || state == State.ERROR) {
                openInternal(sessionPlan) { result ->
                    result.exceptionOrNull()?.let { emitError(it) }
                }
            }
        }
    }

    private fun buildPlan(config: OpenConfig): SessionPlan {
        val caps = capabilities(config.cameraId)
        val still = CameraMath.selectStillSize(caps.jpegSizes, config.aspect)
            ?: throw CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Camera ${config.cameraId} reports no JPEG output sizes")
        val preview = CameraMath.selectPreviewSize(caps.previewSizes, still)
            ?: throw CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Camera ${config.cameraId} reports no preview sizes")
        val producer = ensureSurfaceProducer()
        producer.setSize(preview.width, preview.height)
        return SessionPlan(config, caps, preview, still, producer.surface)
    }

    private fun ensureSurfaceProducer(): TextureRegistry.SurfaceProducer {
        surfaceProducer?.let { return it }
        val producer = textures.createSurfaceProducer(TextureRegistry.SurfaceLifecycle.resetInBackground)
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                surfaceValid = true
                reopenIfWanted()
            }

            override fun onSurfaceCleanup() {
                // The surface is invalid once this returns, so the session must be gone first.
                surfaceValid = false
                runOnCameraThreadAndWait { closeInternal("preview surface released") }
            }
        })
        surfaceProducer = producer
        surfaceValid = true
        return producer
    }

    // ------------------------------------------------------------------ camera thread internals

    @SuppressLint("MissingPermission") // checked in open()/reopenIfWanted()
    private fun openInternal(sessionPlan: SessionPlan, callback: (Result<Map<String, Any?>>) -> Unit) {
        closeInternal("reopening")
        val gen = ++generation
        state = State.OPENING
        plan = sessionPlan
        pendingOpen = callback
        emitState()
        Log.i(TAG, "Opening camera ${sessionPlan.config.cameraId}: still=${sessionPlan.stillSize} preview=${sessionPlan.previewSize}")
        try {
            cameraManager.openCamera(sessionPlan.config.cameraId, cameraExecutor, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (gen != generation) {
                        camera.close()
                        return
                    }
                    device = camera
                    createSession(gen, camera, sessionPlan)
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    if (gen != generation) return
                    device = null
                    fail(CameraException(CameraErrorCode.DISCONNECTED, "The camera was taken by another app or disconnected"))
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    if (gen != generation) return
                    device = null
                    fail(CameraException(mapDeviceError(error), "Camera device error $error"))
                }
            })
        } catch (e: CameraAccessException) {
            fail(e.toCameraException())
        } catch (e: SecurityException) {
            fail(CameraException(CameraErrorCode.PERMISSION_DENIED, "Camera permission not granted", e))
        } catch (e: IllegalArgumentException) {
            fail(CameraException(CameraErrorCode.CAMERA_NOT_FOUND, "Camera ${sessionPlan.config.cameraId} does not exist", e))
        }
    }

    private fun createSession(gen: Int, camera: CameraDevice, sessionPlan: SessionPlan) {
        val reader = ImageReader.newInstance(sessionPlan.stillSize.width, sessionPlan.stillSize.height, ImageFormat.JPEG, 2)
        reader.setOnImageAvailableListener({ onJpegAvailable(gen, it) }, cameraHandler)
        jpegReader = reader

        val outputs = listOf(OutputConfiguration(sessionPlan.surface), OutputConfiguration(reader.surface))
        val sessionConfig = SessionConfiguration(
            SessionConfiguration.SESSION_REGULAR, outputs, cameraExecutor,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(s: CameraCaptureSession) {
                    if (gen != generation) {
                        s.close()
                        return
                    }
                    session = s
                    try {
                        startPreview(camera, s, sessionPlan)
                    } catch (e: CameraAccessException) {
                        fail(e.toCameraException())
                        return
                    } catch (e: IllegalStateException) {
                        fail(CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Session closed while starting preview", e))
                        return
                    }
                    state = State.PREVIEWING
                    val info = openInfo(sessionPlan)
                    pendingOpen?.let { cb -> mainHandler.post { cb(Result.success(info)) } }
                    pendingOpen = null
                    emitState(info)
                }

                override fun onConfigureFailed(s: CameraCaptureSession) {
                    if (gen != generation) return
                    fail(CameraException(CameraErrorCode.SESSION_CONFIGURATION, "The camera rejected the stream configuration"))
                }
            },
        )
        try {
            camera.createCaptureSession(sessionConfig)
        } catch (e: CameraAccessException) {
            fail(e.toCameraException())
        } catch (e: IllegalArgumentException) {
            fail(CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Invalid session configuration", e))
        }
    }

    private fun startPreview(camera: CameraDevice, s: CameraCaptureSession, sessionPlan: SessionPlan) {
        val builder = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
            addTarget(sessionPlan.surface)
            set(CaptureRequest.CONTROL_MODE, CameraMetadata.CONTROL_MODE_AUTO)
            set(CaptureRequest.CONTROL_AF_MODE, previewAfMode(sessionPlan.caps))
            set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
        }
        previewBuilder = builder
        s.setRepeatingRequest(builder.build(), previewCallback, cameraHandler)
    }

    private fun previewAfMode(caps: CameraCapabilities): Int = when {
        CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE in caps.afModes -> CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE
        CameraMetadata.CONTROL_AF_MODE_AUTO in caps.afModes -> CameraMetadata.CONTROL_AF_MODE_AUTO
        else -> CameraMetadata.CONTROL_AF_MODE_OFF
    }

    /** Releases session, device and readers. Safe to call in any state. Camera thread only. */
    private fun closeInternal(reason: String) {
        generation++
        val hadSomething = device != null || session != null || state != State.CLOSED
        pendingOpen?.let { cb ->
            mainHandler.post { cb(Result.failure(CameraException(CameraErrorCode.INVALID_STATE, "Camera closed before it finished opening ($reason)"))) }
        }
        pendingOpen = null
        capture?.let { failCapture(it, CameraException(CameraErrorCode.CAPTURE_FAILED, "Camera closed during capture ($reason)")) }
        capture = null
        try {
            session?.close()
        } catch (e: Exception) {
            Log.w(TAG, "session.close failed", e)
        }
        session = null
        try {
            device?.close()
        } catch (e: Exception) {
            Log.w(TAG, "device.close failed", e)
        }
        device = null
        jpegReader?.close()
        jpegReader = null
        previewBuilder = null
        plan = null
        if (hadSomething) {
            Log.i(TAG, "Camera closed: $reason")
            state = State.CLOSED
            emitState()
        }
        state = State.CLOSED
    }

    private fun fail(e: CameraException) {
        Log.e(TAG, "Camera failure ${e.code}: ${e.message}", e)
        val cb = pendingOpen
        pendingOpen = null
        closeInternal("error ${e.code.wire}")
        state = State.ERROR
        if (cb != null) mainHandler.post { cb(Result.failure(e)) } else emitError(e)
        emitState()
    }

    // ------------------------------------------------------------------ still capture

    private enum class Step { WAITING_AF_LOCK, WAITING_PRECAPTURE, WAITING_NON_PRECAPTURE, CAPTURING_STILL }

    private class PendingCapture(
        val gen: Int,
        val jpegOrientation: Int,
        val callback: (Result<Map<String, Any?>>) -> Unit,
        val watchdog: Runnable,
    ) {
        val startedMs = SystemClock.elapsedRealtime()
        var step = Step.WAITING_AF_LOCK
        var stepStartedMs = startedMs
        var triggerSeen = false

        fun enter(next: Step) {
            step = next
            stepStartedMs = SystemClock.elapsedRealtime()
            triggerSeen = false
        }

        fun stepTimedOut(limitMs: Long) = SystemClock.elapsedRealtime() - stepStartedMs > limitMs
    }

    private fun startCapture(deviceDegrees: Int, callback: (Result<Map<String, Any?>>) -> Unit) {
        val sessionPlan = plan
        val s = session
        val builder = previewBuilder
        if (state != State.PREVIEWING || sessionPlan == null || s == null || builder == null) {
            val msg = if (state == State.CAPTURING) "A capture is already in progress" else "Camera is not ready (state=${state.wire})"
            mainHandler.post { callback(Result.failure(CameraException(CameraErrorCode.INVALID_STATE, msg))) }
            return
        }
        val gen = generation
        val jpegOrientation = CameraMath.jpegOrientation(sessionPlan.caps.sensorOrientation, deviceDegrees, sessionPlan.caps.frontFacing)
        val watchdog = Runnable {
            capture?.takeIf { it.gen == gen }?.let {
                capture = null
                failCapture(it, CameraException(CameraErrorCode.CAPTURE_FAILED, "Capture timed out"))
                restorePreview()
            }
        }
        val pending = PendingCapture(gen, jpegOrientation, callback, watchdog)
        capture = pending
        state = State.CAPTURING
        emitState()
        sendEvent(mapOf("event" to "captureStarted"))
        cameraHandler.postDelayed(watchdog, CAPTURE_TIMEOUT_MS)

        val afMode = builder.get(CaptureRequest.CONTROL_AF_MODE)
        val afCanLock = afMode == CameraMetadata.CONTROL_AF_MODE_AUTO || afMode == CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE
        try {
            if (afCanLock) {
                pending.enter(Step.WAITING_AF_LOCK)
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_START)
                s.capture(builder.build(), previewCallback, cameraHandler)
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
            } else {
                runPrecapture(pending, s, builder)
            }
        } catch (e: Exception) {
            capture = null
            failCapture(pending, CameraException(CameraErrorCode.CAPTURE_FAILED, "Could not start capture", e))
            restorePreview()
        }
    }

    private fun runPrecapture(pending: PendingCapture, s: CameraCaptureSession, builder: CaptureRequest.Builder) {
        pending.enter(Step.WAITING_PRECAPTURE)
        builder.set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CameraMetadata.CONTROL_AE_PRECAPTURE_TRIGGER_START)
        s.capture(builder.build(), previewCallback, cameraHandler)
        builder.set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CameraMetadata.CONTROL_AE_PRECAPTURE_TRIGGER_IDLE)
    }

    private val previewCallback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(s: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
            val pending = capture ?: return
            if (pending.gen != generation) return
            try {
                advanceCapture(pending, s, request, result)
            } catch (e: Exception) {
                capture = null
                failCapture(pending, CameraException(CameraErrorCode.CAPTURE_FAILED, "Capture sequence failed", e))
                restorePreview()
            }
        }
    }

    private fun advanceCapture(pending: PendingCapture, s: CameraCaptureSession, request: CaptureRequest, result: CaptureResult) {
        val builder = previewBuilder ?: return
        val afState = result.get(CaptureResult.CONTROL_AF_STATE)
        val aeState = result.get(CaptureResult.CONTROL_AE_STATE)
        when (pending.step) {
            Step.WAITING_AF_LOCK -> {
                // Ignore results from frames issued before the trigger.
                if (request.get(CaptureRequest.CONTROL_AF_TRIGGER) == CameraMetadata.CONTROL_AF_TRIGGER_START) pending.triggerSeen = true
                if (!pending.triggerSeen && !pending.stepTimedOut(AF_TIMEOUT_MS)) return
                val locked = afState == null ||
                    afState == CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED ||
                    afState == CaptureResult.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED
                if (!locked && !pending.stepTimedOut(AF_TIMEOUT_MS)) return
                if (!locked) Log.w(TAG, "AF lock timed out (afState=$afState); capturing anyway")
                if (aeState == null || aeState == CaptureResult.CONTROL_AE_STATE_CONVERGED) {
                    takeStill(pending, s)
                } else {
                    runPrecapture(pending, s, builder)
                }
            }
            Step.WAITING_PRECAPTURE -> {
                if (request.get(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER) == CameraMetadata.CONTROL_AE_PRECAPTURE_TRIGGER_START) pending.triggerSeen = true
                if (!pending.triggerSeen && !pending.stepTimedOut(AE_TIMEOUT_MS)) return
                val started = aeState == null ||
                    aeState == CaptureResult.CONTROL_AE_STATE_PRECAPTURE ||
                    aeState == CaptureResult.CONTROL_AE_STATE_FLASH_REQUIRED ||
                    aeState == CaptureResult.CONTROL_AE_STATE_CONVERGED
                if (started || pending.stepTimedOut(AE_TIMEOUT_MS)) pending.enter(Step.WAITING_NON_PRECAPTURE)
            }
            Step.WAITING_NON_PRECAPTURE -> {
                if (aeState != CaptureResult.CONTROL_AE_STATE_PRECAPTURE || pending.stepTimedOut(AE_TIMEOUT_MS)) {
                    takeStill(pending, s)
                }
            }
            Step.CAPTURING_STILL -> Unit
        }
    }

    private fun takeStill(pending: PendingCapture, s: CameraCaptureSession) {
        val camera = device ?: throw IllegalStateException("No camera device")
        val reader = jpegReader ?: throw IllegalStateException("No JPEG reader")
        val sessionPlan = plan ?: throw IllegalStateException("No session plan")
        val preview = previewBuilder ?: throw IllegalStateException("No preview request")
        pending.enter(Step.CAPTURING_STILL)
        val caps = sessionPlan.caps
        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
            addTarget(reader.surface)
            set(CaptureRequest.CONTROL_MODE, CameraMetadata.CONTROL_MODE_AUTO)
            set(CaptureRequest.CONTROL_AF_MODE, preview.get(CaptureRequest.CONTROL_AF_MODE))
            set(CaptureRequest.CONTROL_AE_MODE, preview.get(CaptureRequest.CONTROL_AE_MODE))
            set(CaptureRequest.JPEG_ORIENTATION, pending.jpegOrientation)
            set(CaptureRequest.JPEG_QUALITY, JPEG_QUALITY)
            // The HAL's own highest-quality processing modes, when offered. No extra filtering.
            if (CameraMetadata.NOISE_REDUCTION_MODE_HIGH_QUALITY in caps.noiseReductionModes) {
                set(CaptureRequest.NOISE_REDUCTION_MODE, CameraMetadata.NOISE_REDUCTION_MODE_HIGH_QUALITY)
            }
            if (CameraMetadata.EDGE_MODE_HIGH_QUALITY in caps.edgeModes) {
                set(CaptureRequest.EDGE_MODE, CameraMetadata.EDGE_MODE_HIGH_QUALITY)
            }
        }
        s.capture(request.build(), object : CameraCaptureSession.CaptureCallback() {
            override fun onCaptureFailed(session: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure) {
                val current = capture ?: return
                if (current !== pending) return
                capture = null
                failCapture(pending, CameraException(CameraErrorCode.CAPTURE_FAILED, "Camera reported capture failure (reason ${failure.reason})"))
                restorePreview()
            }
        }, cameraHandler)
    }

    private fun onJpegAvailable(gen: Int, reader: ImageReader) {
        val image = try {
            reader.acquireNextImage()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "acquireNextImage failed", e)
            null
        } ?: return
        val pending = capture
        if (gen != generation || pending == null || pending.step != Step.CAPTURING_STILL) {
            image.close()
            return
        }
        val bytes: ByteArray
        val width = image.width
        val height = image.height
        try {
            val buffer = image.planes[0].buffer
            bytes = ByteArray(buffer.remaining())
            buffer.get(bytes)
        } finally {
            image.close()
        }
        capture = null
        cameraHandler.removeCallbacks(pending.watchdog)
        restorePreview()

        val jpegAtMs = SystemClock.elapsedRealtime()
        Log.i(TAG, "JPEG received ${width}x$height (${bytes.size} bytes) ${jpegAtMs - pending.startedMs} ms after shutter press")
        val takenAt = System.currentTimeMillis()
        val baseName = mediaSaver.nextBaseName()
        ioScope.launch {
            val result = runCatching {
                val saved = mediaSaver.saveImage(bytes, baseName, "image/jpeg", "jpg", takenAt)
                Log.i(TAG, "Saved in ${SystemClock.elapsedRealtime() - jpegAtMs} ms")
                val exifOrientation = runCatching {
                    ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_UNDEFINED,
                    )
                }.getOrDefault(ExifInterface.ORIENTATION_UNDEFINED)
                Log.i(TAG, "Saved ${saved.displayName}: ${width}x$height, ${saved.sizeBytes} bytes, exifOrientation=$exifOrientation")
                mapOf(
                    "uri" to saved.uri.toString(),
                    "displayName" to saved.displayName,
                    "width" to width,
                    "height" to height,
                    "sizeBytes" to saved.sizeBytes,
                    "jpegOrientation" to pending.jpegOrientation,
                    "exifOrientation" to exifOrientation,
                )
            }
            result.exceptionOrNull()?.let { Log.e(TAG, "Saving capture failed", it) }
            mainHandler.post {
                pending.callback(result.recoverCatching { throw it.asCameraException(CameraErrorCode.SAVE_FAILED) })
                result.getOrNull()?.let { sendEvent(mapOf("event" to "captureCompleted") + it) }
            }
        }
    }

    /** Unlocks AF/AE after a capture attempt and returns to the repeating preview. */
    private fun restorePreview() {
        val s = session
        val builder = previewBuilder
        if (s != null && builder != null) {
            try {
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_CANCEL)
                s.capture(builder.build(), null, cameraHandler)
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
                s.setRepeatingRequest(builder.build(), previewCallback, cameraHandler)
            } catch (e: Exception) {
                fail(CameraException(CameraErrorCode.CAMERA_DEVICE, "Could not resume preview after capture", e))
                return
            }
        }
        if (state == State.CAPTURING) {
            state = State.PREVIEWING
            emitState()
        }
    }

    private fun failCapture(pending: PendingCapture, e: CameraException) {
        cameraHandler.removeCallbacks(pending.watchdog)
        Log.e(TAG, "Capture failed: ${e.message}", e)
        mainHandler.post { pending.callback(Result.failure(e)) }
    }

    // ------------------------------------------------------------------ helpers

    private fun openInfo(sessionPlan: SessionPlan): Map<String, Any?> = mapOf(
        "cameraId" to sessionPlan.config.cameraId,
        "aspect" to sessionPlan.config.aspect.wire,
        "textureId" to (surfaceProducer?.id() ?: -1L),
        "previewWidth" to sessionPlan.previewSize.width,
        "previewHeight" to sessionPlan.previewSize.height,
        "stillWidth" to sessionPlan.stillSize.width,
        "stillHeight" to sessionPlan.stillSize.height,
        "sensorOrientation" to sessionPlan.caps.sensorOrientation,
        "facing" to sessionPlan.caps.facing.wire,
        "handlesCropAndRotation" to (surfaceProducer?.handlesCropAndRotation() ?: true),
    )

    private fun emitState(info: Map<String, Any?>? = null) {
        sendEvent(mapOf("event" to "state", "state" to state.wire, "info" to info))
    }

    private fun emitError(e: Throwable) {
        val ce = e.asCameraException(CameraErrorCode.UNKNOWN)
        sendEvent(mapOf("event" to "error", "code" to ce.code.wire, "message" to ce.message))
    }

    /** The only way events leave the engine: Flutter channels must be used on the main thread. */
    private fun sendEvent(payload: Map<String, Any?>) {
        if (Looper.myLooper() == Looper.getMainLooper()) emit(payload) else mainHandler.post { emit(payload) }
    }

    private fun hasCameraPermission() =
        ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun runOnCameraThreadAndWait(block: () -> Unit) {
        if (Looper.myLooper() == cameraThread.looper) {
            block()
            return
        }
        val latch = CountDownLatch(1)
        if (!cameraHandler.post { try { block() } finally { latch.countDown() } }) return
        if (!latch.await(CLOSE_WAIT_MS, TimeUnit.MILLISECONDS)) Log.w(TAG, "Timed out waiting for camera thread")
    }

    private fun mapDeviceError(error: Int): CameraErrorCode = when (error) {
        CameraDevice.StateCallback.ERROR_CAMERA_IN_USE -> CameraErrorCode.CAMERA_IN_USE
        CameraDevice.StateCallback.ERROR_MAX_CAMERAS_IN_USE -> CameraErrorCode.MAX_CAMERAS_IN_USE
        CameraDevice.StateCallback.ERROR_CAMERA_DISABLED -> CameraErrorCode.CAMERA_DISABLED
        CameraDevice.StateCallback.ERROR_CAMERA_SERVICE -> CameraErrorCode.CAMERA_SERVICE
        else -> CameraErrorCode.CAMERA_DEVICE
    }

    companion object {
        private const val TAG = "PoseCam/CameraEngine"
        private const val JPEG_QUALITY: Byte = 100
        private const val AF_TIMEOUT_MS = 1500L
        private const val AE_TIMEOUT_MS = 1500L
        private const val CAPTURE_TIMEOUT_MS = 10_000L
        private const val CLOSE_WAIT_MS = 3000L
    }
}

internal fun CameraAccessException.toCameraException(): CameraException {
    val code = when (reason) {
        CameraAccessException.CAMERA_IN_USE -> CameraErrorCode.CAMERA_IN_USE
        CameraAccessException.MAX_CAMERAS_IN_USE -> CameraErrorCode.MAX_CAMERAS_IN_USE
        CameraAccessException.CAMERA_DISABLED -> CameraErrorCode.CAMERA_DISABLED
        CameraAccessException.CAMERA_DISCONNECTED -> CameraErrorCode.DISCONNECTED
        else -> CameraErrorCode.CAMERA_DEVICE
    }
    return CameraException(code, message ?: "Camera access error", this)
}

internal fun Throwable.asCameraException(fallback: CameraErrorCode): CameraException =
    this as? CameraException ?: CameraException(fallback, message ?: javaClass.simpleName, this)
