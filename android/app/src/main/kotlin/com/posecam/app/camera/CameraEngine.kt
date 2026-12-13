package com.posecam.app.camera

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.DngCreator
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.media.Image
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
import com.posecam.app.pose.LivePoseAnalyzer
import com.posecam.app.pose.PoseMath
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

    /** [stillSize] = explicit capture resolution (from jpegSizes or jpegHighResolutionSizes). */
    data class OpenConfig(
        val cameraId: String,
        val aspect: CaptureAspect,
        val stillSize: Dim? = null,
        /** Also capture RAW_SENSOR and save a DNG next to each JPEG (if the camera supports it). */
        val raw: Boolean = false,
        /** Add a small YUV stream for live pose detection (pose match). */
        val poseAnalysis: Boolean = false,
    )

    private data class SessionPlan(
        val config: OpenConfig,
        val caps: CameraCapabilities,
        val previewSize: Dim,
        val stillSize: Dim,
        val surface: Surface,
        val characteristics: CameraCharacteristics,
        /** Largest RAW_SENSOR size when RAW capture is enabled and supported. */
        val rawSize: Dim? = null,
        /** Size of the pose-analysis YUV stream, when pose match is on. */
        val analysisSize: Dim? = null,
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
    private var rawReader: ImageReader? = null
    private var analysisReader: ImageReader? = null
    // Main thread: results that arrive after Flutter turned detection off are dropped here, in
    // the same thread that handles setPoseDetection, so none can follow the "off" reply.
    private var poseDetectionWanted = false
    private val poseAnalyzer = LivePoseAnalyzer { landmarks ->
        mainHandler.post { if (poseDetectionWanted) emit(mapOf("event" to "pose", "landmarks" to landmarks)) }
    }
    private var plan: SessionPlan? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var pendingOpen: ((Result<Map<String, Any?>>) -> Unit)? = null
    private var capture: PendingCapture? = null
    private var captureTriggeredAf = false

    // Settings (camera thread). Kept across reopen of the same camera, reset for another camera.
    private var settings = CameraSettings()
    private var derived = CaptureRequestFactory.Derived()
    private var settingsCameraId: String? = null

    // Latest values reported by the camera (camera thread).
    private var liveIso: Int? = null
    private var liveExposureNs: Long? = null
    private var liveFocusDistance: Float? = null
    private var liveAfState: Int? = null
    private var liveAeState: Int? = null
    private var lastExposureEventMs = 0L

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

    /**
     * Closes the camera. [keepSettings] keeps the user's settings for the next open of the same
     * camera (the screen was only covered); otherwise the next open starts from defaults.
     */
    fun close(keepSettings: Boolean = false, callback: (Result<Unit>) -> Unit) {
        desiredConfig = null
        orientation.disable()
        cameraHandler.post {
            if (!keepSettings) settingsCameraId = null
            closeInternal("closed by app")
            mainHandler.post { callback(Result.success(Unit)) }
        }
    }

    fun capture(callback: (Result<Map<String, Any?>>) -> Unit) {
        val jpegOrientationDegrees = orientation.degrees
        cameraHandler.post { startCapture(jpegOrientationDegrees, callback) }
    }

    /** Applies a partial settings update; replies with the settings actually applied. */
    fun updateSettings(update: Map<String, Any?>, callback: (Result<Map<String, Any?>>) -> Unit) {
        cameraHandler.post { applySettingsInternal(update, callback) }
    }

    /** Focus and meter at a normalized point of the upright preview (0..1). */
    fun focusAt(x: Float, y: Float, callback: (Result<Map<String, Any?>>) -> Unit) = updateSettings(
        mapOf("focusMode" to CameraSettings.FocusMode.POINT.wire, "focusPointX" to x, "focusPointY" to y, "aeAfLock" to false),
        callback,
    )

    /** Back to continuous autofocus and whole-frame metering; releases AE/AF lock. */
    fun resetFocus(callback: (Result<Map<String, Any?>>) -> Unit) = updateSettings(
        mapOf(
            "focusMode" to CameraSettings.FocusMode.CONTINUOUS.wire, "focusPointX" to null,
            "focusPointY" to null, "aeAfLock" to false,
        ),
        callback,
    )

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

    /** Live pose detection on/off (only has an effect while the session has an analysis stream). */
    fun setPoseDetection(enabled: Boolean) {
        poseDetectionWanted = enabled
        poseAnalyzer.enabled = enabled
    }

    fun dispose() {
        poseAnalyzer.dispose()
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
        val requested = config.stillSize
        if (requested != null && requested !in caps.jpegSizes && requested !in caps.jpegHighResolutionSizes) {
            throw CameraException(CameraErrorCode.INVALID_ARGUMENT, "Camera ${config.cameraId} does not offer ${requested} JPEG output")
        }
        val still = requested ?: CameraMath.selectStillSize(caps.jpegSizes, config.aspect)
            ?: throw CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Camera ${config.cameraId} reports no JPEG output sizes")
        val preview = CameraMath.selectPreviewSize(caps.previewSizes, still)
            ?: throw CameraException(CameraErrorCode.SESSION_CONFIGURATION, "Camera ${config.cameraId} reports no preview sizes")
        val characteristics = try {
            cameraManager.getCameraCharacteristics(config.cameraId)
        } catch (e: CameraAccessException) {
            throw e.toCameraException()
        }
        val raw = if (config.raw && caps.supportsRaw) caps.rawSizes.maxByOrNull { it.area } else null
        val producer = ensureSurfaceProducer()
        producer.setSize(preview.width, preview.height)
        val analysis = if (config.poseAnalysis) PoseMath.selectAnalysisSize(caps.yuvSizes, preview) else null
        return SessionPlan(config, caps, preview, still, producer.surface, characteristics, raw, analysis)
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
        if (settingsCameraId != sessionPlan.config.cameraId) {
            settings = CameraSettings()
            derived = CaptureRequestFactory.Derived()
            settingsCameraId = sessionPlan.config.cameraId
        } else {
            settings = runCatching { settings.validated(sessionPlan.caps) }.getOrElse { CameraSettings() }
        }
        liveIso = null; liveExposureNs = null; liveFocusDistance = null; liveAfState = null; liveAeState = null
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
        analysisReader?.close()
        analysisReader = null
        poseAnalyzer.newSession()
        val analysis = sessionPlan.analysisSize?.let { size ->
            // Frames are copied and released right away by the analyzer, so 2 buffers suffice.
            ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 2).also {
                val rotation = sessionPlan.caps.sensorOrientation
                it.setOnImageAvailableListener({ r -> poseAnalyzer.onImageAvailable(r, rotation) }, poseAnalyzer.handler)
            }
        }
        analysisReader = analysis
        val reader = ImageReader.newInstance(sessionPlan.stillSize.width, sessionPlan.stillSize.height, ImageFormat.JPEG, 2)
        reader.setOnImageAvailableListener({ onJpegAvailable(gen, it) }, cameraHandler)
        jpegReader = reader
        val raw = sessionPlan.rawSize?.let { size ->
            // 3 buffers: one being written to a DNG in the background while the next shot arrives.
            ImageReader.newInstance(size.width, size.height, ImageFormat.RAW_SENSOR, 3).also {
                it.setOnImageAvailableListener({ r -> onRawAvailable(gen, r) }, cameraHandler)
            }
        }
        rawReader = raw

        val outputs = listOfNotNull(
            OutputConfiguration(sessionPlan.surface),
            OutputConfiguration(reader.surface),
            raw?.let { OutputConfiguration(it.surface) },
            analysis?.let { OutputConfiguration(it.surface) },
        )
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
                    val caps = sessionPlan.caps
                    if (sessionPlan.analysisSize != null) {
                        // Pose match is the optional extra: drop it before touching capture settings.
                        Log.w(TAG, "Session with analysis ${sessionPlan.analysisSize} rejected; retrying without pose match")
                        sendEvent(mapOf(
                            "event" to "warning", "code" to "poseUnavailable",
                            "message" to "Pose match isn't available with these camera settings on this phone.",
                        ))
                        jpegReader?.close(); jpegReader = null
                        rawReader?.close(); rawReader = null
                        val retry = sessionPlan.copy(analysisSize = null)
                        plan = retry
                        createSession(gen, camera, retry)
                        return
                    }
                    if (sessionPlan.rawSize != null) {
                        Log.w(TAG, "Session with RAW ${sessionPlan.rawSize} rejected; retrying JPEG only")
                        sendEvent(mapOf(
                            "event" to "warning", "code" to "rawFallback",
                            "message" to "RAW capture is not supported with this resolution on this camera; saving JPEG only.",
                        ))
                        jpegReader?.close(); jpegReader = null
                        rawReader?.close(); rawReader = null
                        val retry = sessionPlan.copy(rawSize = null)
                        plan = retry
                        createSession(gen, camera, retry)
                        return
                    }
                    val fallback = CameraMath.selectStillSize(caps.jpegSizes, sessionPlan.config.aspect)
                    if (sessionPlan.stillSize !in caps.jpegSizes && fallback != null) {
                        // High-resolution sizes are outside the guaranteed stream combinations.
                        Log.w(TAG, "Session with ${sessionPlan.stillSize} rejected; falling back to $fallback")
                        sendEvent(mapOf(
                            "event" to "warning", "code" to "resolutionFallback",
                            "message" to "${sessionPlan.stillSize} is not supported together with the preview on this camera; using $fallback.",
                        ))
                        jpegReader?.close()
                        jpegReader = null
                        val retry = sessionPlan.copy(stillSize = fallback)
                        plan = retry
                        createSession(gen, camera, retry)
                        return
                    }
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
            analysisReader?.let { addTarget(it.surface) }
        }
        CaptureRequestFactory.apply(builder, settings, sessionPlan.caps, derived, sessionPlan.previewSize)
        previewBuilder = builder
        s.setRepeatingRequest(builder.build(), previewCallback, cameraHandler)
    }

    // ------------------------------------------------------------------ settings (camera thread)

    private fun applySettingsInternal(update: Map<String, Any?>, callback: (Result<Map<String, Any?>>) -> Unit) {
        fun reply(r: Result<Map<String, Any?>>) = mainHandler.post { callback(r) }
        val sessionPlan = plan
        val s = session
        val builder = previewBuilder
        if (state != State.PREVIEWING || sessionPlan == null || s == null || builder == null) {
            reply(Result.failure(CameraException(CameraErrorCode.INVALID_STATE, "Camera is not ready (state=${state.wire})")))
            return
        }
        val caps = sessionPlan.caps
        val old = settings
        val oldDerived = derived
        val next = try {
            old.merge(update).validated(caps)
        } catch (e: CameraException) {
            reply(Result.failure(e))
            return
        }
        val nextDerived = if (next.iso != old.iso || next.exposureNs != old.exposureNs) {
            CaptureRequestFactory.derive(next, caps, liveIso, liveExposureNs)
        } else oldDerived
        try {
            CaptureRequestFactory.apply(builder, next, caps, nextDerived, sessionPlan.previewSize)
            s.setRepeatingRequest(builder.build(), previewCallback, cameraHandler)
            val afControllable = next.focusMode != CameraSettings.FocusMode.MANUAL &&
                builder.get(CaptureRequest.CONTROL_AF_MODE) != CameraMetadata.CONTROL_AF_MODE_OFF
            when {
                // New tap point: run a single AF scan there; AF_MODE_AUTO then holds focus.
                next.focusMode == CameraSettings.FocusMode.POINT && update.containsKey("focusPointX") && caps.supportsTapToFocus ->
                    sendAfTrigger(s, builder, CameraMetadata.CONTROL_AF_TRIGGER_START)
                next.aeAfLock && !old.aeAfLock && afControllable ->
                    sendAfTrigger(s, builder, CameraMetadata.CONTROL_AF_TRIGGER_START)
                (!next.aeAfLock && old.aeAfLock || old.focusMode == CameraSettings.FocusMode.POINT &&
                    next.focusMode == CameraSettings.FocusMode.CONTINUOUS) && afControllable ->
                    sendAfTrigger(s, builder, CameraMetadata.CONTROL_AF_TRIGGER_CANCEL)
            }
            settings = next
            derived = nextDerived
            Log.d(TAG, "Settings applied: $next derived=$nextDerived")
            reply(Result.success(appliedSettings()))
        } catch (e: Exception) {
            Log.e(TAG, "Applying settings failed; restoring previous settings", e)
            runCatching {
                CaptureRequestFactory.apply(builder, old, caps, oldDerived, sessionPlan.previewSize)
                s.setRepeatingRequest(builder.build(), previewCallback, cameraHandler)
            }.onFailure { Log.e(TAG, "Restoring previous settings failed", it) }
            reply(Result.failure(CameraException(CameraErrorCode.SESSION_CONFIGURATION, "The camera could not apply this setting", e)))
        }
    }

    private fun sendAfTrigger(s: CameraCaptureSession, builder: CaptureRequest.Builder, trigger: Int) {
        builder.set(CaptureRequest.CONTROL_AF_TRIGGER, trigger)
        s.capture(builder.build(), previewCallback, cameraHandler)
        builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
    }

    private fun appliedSettings(): Map<String, Any?> {
        val caps = plan?.caps
        return settings.toMap() + mapOf(
            "derivedIso" to derived.iso,
            "derivedExposureNs" to derived.exposureNs,
            "aeStrategy" to (caps?.let { CaptureRequestFactory.aeStrategy(settings, it).name.lowercase() } ?: "auto"),
        )
    }

    private fun recordLive(result: CaptureResult) {
        result.get(CaptureResult.SENSOR_SENSITIVITY)?.let { liveIso = it }
        result.get(CaptureResult.SENSOR_EXPOSURE_TIME)?.let { liveExposureNs = it }
        result.get(CaptureResult.LENS_FOCUS_DISTANCE)?.let { liveFocusDistance = it }
        liveAfState = result.get(CaptureResult.CONTROL_AF_STATE)
        liveAeState = result.get(CaptureResult.CONTROL_AE_STATE)
        val now = SystemClock.elapsedRealtime()
        if (now - lastExposureEventMs >= EXPOSURE_EVENT_INTERVAL_MS) {
            lastExposureEventMs = now
            sendEvent(mapOf(
                "event" to "exposure",
                "iso" to liveIso,
                "exposureNs" to liveExposureNs,
                "focusDistance" to liveFocusDistance?.toDouble(),
                "afState" to liveAfState,
                "aeState" to liveAeState,
            ))
        }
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
        rawReader?.close()
        rawReader = null
        analysisReader?.close()
        analysisReader = null
        poseAnalyzer.newSession()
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

        /** Flash may fire: AE precapture is mandatory. */
        var forcePrecapture = false

        /** Auto exposure without lock: precapture if AE has not converged. */
        var allowPrecapture = false

        var wantsRaw = false
        var jpegBytes: ByteArray? = null
        var jpegWidth = 0
        var jpegHeight = 0
        var rawImage: Image? = null
        var stillResult: TotalCaptureResult? = null

        val complete: Boolean
            get() = jpegBytes != null && (!wantsRaw || (rawImage != null && stillResult != null))

        fun releaseRaw() {
            rawImage?.close()
            rawImage = null
        }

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
        val required = MediaSaver.requiredBytes(sessionPlan.stillSize.area, sessionPlan.rawSize?.area)
        val available = mediaSaver.availableBytes()
        if (!MediaSaver.hasRoom(available, required)) {
            val msg = "Not enough storage: ${(available ?: 0) / 1_000_000} MB free, about ${required / 1_000_000} MB needed"
            Log.w(TAG, msg)
            mainHandler.post { callback(Result.failure(CameraException(CameraErrorCode.INSUFFICIENT_STORAGE, msg))) }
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
        pending.wantsRaw = rawReader != null
        capture = pending
        state = State.CAPTURING
        emitState()
        sendEvent(mapOf("event" to "captureStarted"))
        cameraHandler.postDelayed(watchdog, CAPTURE_TIMEOUT_MS)

        val st = settings
        val autoExposure = CaptureRequestFactory.aeStrategy(st, sessionPlan.caps) == CaptureRequestFactory.AeStrategy.AUTO
        pending.forcePrecapture = autoExposure && (st.flash == CameraSettings.FlashSetting.AUTO || st.flash == CameraSettings.FlashSetting.ON)
        pending.allowPrecapture = autoExposure && !st.aeAfLock
        // Lock focus for the shot only in continuous AF; a tapped point or AE/AF lock is already
        // locked, and manual focus has nothing to lock.
        val afMode = builder.get(CaptureRequest.CONTROL_AF_MODE)
        val afCanLock = st.focusMode == CameraSettings.FocusMode.CONTINUOUS && !st.aeAfLock &&
            (afMode == CameraMetadata.CONTROL_AF_MODE_AUTO || afMode == CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
        captureTriggeredAf = afCanLock
        try {
            when {
                afCanLock -> {
                    pending.enter(Step.WAITING_AF_LOCK)
                    builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_START)
                    s.capture(builder.build(), previewCallback, cameraHandler)
                    builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
                }
                needsPrecapture(pending, liveAeState) -> runPrecapture(pending, s, builder)
                else -> takeStill(pending, s)
            }
        } catch (e: Exception) {
            capture = null
            failCapture(pending, CameraException(CameraErrorCode.CAPTURE_FAILED, "Could not start capture", e))
            restorePreview()
        }
    }

    private fun needsPrecapture(pending: PendingCapture, aeState: Int?): Boolean =
        pending.forcePrecapture || (pending.allowPrecapture && aeState != null && aeState != CaptureResult.CONTROL_AE_STATE_CONVERGED)

    private fun runPrecapture(pending: PendingCapture, s: CameraCaptureSession, builder: CaptureRequest.Builder) {
        pending.enter(Step.WAITING_PRECAPTURE)
        builder.set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CameraMetadata.CONTROL_AE_PRECAPTURE_TRIGGER_START)
        s.capture(builder.build(), previewCallback, cameraHandler)
        builder.set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CameraMetadata.CONTROL_AE_PRECAPTURE_TRIGGER_IDLE)
    }

    private val previewCallback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(s: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
            recordLive(result)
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
                if (needsPrecapture(pending, aeState)) runPrecapture(pending, s, builder) else takeStill(pending, s)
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
        pending.enter(Step.CAPTURING_STILL)
        val caps = sessionPlan.caps
        val raw = rawReader
        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
            addTarget(reader.surface)
            if (pending.wantsRaw && raw != null) addTarget(raw.surface)
            // Same zoom/exposure/focus/WB/flash as the preview the user composed with.
            CaptureRequestFactory.apply(this, settings, caps, derived, sessionPlan.previewSize)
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
            override fun onCaptureCompleted(session: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
                if (capture !== pending) return
                pending.stillResult = result
                tryFinishCapture(pending)
            }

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
            Log.w(TAG, "acquireNextImage (JPEG) failed", e)
            null
        } ?: return
        val pending = capture
        if (gen != generation || pending == null || pending.step != Step.CAPTURING_STILL || pending.jpegBytes != null) {
            image.close()
            return
        }
        try {
            val buffer = image.planes[0].buffer
            pending.jpegBytes = ByteArray(buffer.remaining()).also { buffer.get(it) }
            pending.jpegWidth = image.width
            pending.jpegHeight = image.height
        } finally {
            image.close()
        }
        tryFinishCapture(pending)
    }

    private fun onRawAvailable(gen: Int, reader: ImageReader) {
        val image = try {
            reader.acquireNextImage()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "acquireNextImage (RAW) failed", e)
            null
        } ?: return
        val pending = capture
        if (gen != generation || pending == null || pending.step != Step.CAPTURING_STILL || pending.rawImage != null) {
            image.close()
            return
        }
        // Kept open until the DNG is written (DngCreator reads the buffer directly).
        pending.rawImage = image
        tryFinishCapture(pending)
    }

    /** Runs once the JPEG (and, with RAW enabled, the RAW image and its CaptureResult) arrived. */
    private fun tryFinishCapture(pending: PendingCapture) {
        if (capture !== pending || !pending.complete) return
        val sessionPlan = plan ?: return
        capture = null
        cameraHandler.removeCallbacks(pending.watchdog)
        restorePreview()

        val bytes = pending.jpegBytes!!
        val width = pending.jpegWidth
        val height = pending.jpegHeight
        val rawImage = pending.rawImage
        val stillResult = pending.stillResult
        pending.rawImage = null
        val jpegAtMs = SystemClock.elapsedRealtime()
        Log.i(TAG, "Capture complete ${width}x$height (${bytes.size} bytes)${if (rawImage != null) " + RAW ${rawImage.width}x${rawImage.height}" else ""} " +
            "${jpegAtMs - pending.startedMs} ms after shutter press")
        val takenAt = System.currentTimeMillis()
        val baseName = mediaSaver.nextBaseName()
        ioScope.launch {
            val result = runCatching {
                val saved = mediaSaver.saveImage(bytes, baseName, "image/jpeg", "jpg", takenAt)
                val exifOrientation = runCatching {
                    ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_UNDEFINED,
                    )
                }.getOrDefault(ExifInterface.ORIENTATION_UNDEFINED)
                Log.i(TAG, "Saved ${saved.displayName}: ${width}x$height, ${saved.sizeBytes} bytes, exifOrientation=$exifOrientation " +
                    "in ${SystemClock.elapsedRealtime() - jpegAtMs} ms")
                val map = mutableMapOf<String, Any?>(
                    "uri" to saved.uri.toString(),
                    "displayName" to saved.displayName,
                    "width" to width,
                    "height" to height,
                    "sizeBytes" to saved.sizeBytes,
                    "jpegOrientation" to pending.jpegOrientation,
                    "exifOrientation" to exifOrientation,
                )
                if (rawImage != null && stillResult != null) {
                    // The JPEG is already safe; a DNG failure is reported but does not fail the shot.
                    try {
                        val dng = saveDng(sessionPlan, rawImage, stillResult, pending.jpegOrientation, baseName, takenAt)
                        map["rawUri"] = dng.uri.toString()
                        map["rawDisplayName"] = dng.displayName
                        map["rawSizeBytes"] = dng.sizeBytes
                        map["rawWidth"] = rawImage.width
                        map["rawHeight"] = rawImage.height
                    } catch (e: Exception) {
                        Log.e(TAG, "Saving DNG failed", e)
                        map["rawError"] = e.asCameraException(CameraErrorCode.SAVE_FAILED).code.wire
                    } finally {
                        rawImage.close()
                    }
                }
                map.toMap()
            }
            result.exceptionOrNull()?.let {
                Log.e(TAG, "Saving capture failed", it)
                rawImage?.close()
            }
            mainHandler.post {
                pending.callback(result.recoverCatching { throw it.asCameraException(CameraErrorCode.SAVE_FAILED) })
                result.getOrNull()?.let { sendEvent(mapOf("event" to "captureCompleted") + it) }
            }
        }
    }

    private fun saveDng(
        sessionPlan: SessionPlan,
        image: Image,
        result: TotalCaptureResult,
        jpegOrientation: Int,
        baseName: String,
        takenAt: Long,
    ): MediaSaver.Saved {
        val t0 = SystemClock.elapsedRealtime()
        DngCreator(sessionPlan.characteristics, result).use { dng ->
            dng.setOrientation(MediaSaver.exifOrientationFor(jpegOrientation))
            val saved = mediaSaver.saveWith(baseName, "image/x-adobe-dng", "dng", takenAt) { out -> dng.writeImage(out, image) }
            Log.i(TAG, "Saved ${saved.displayName}: ${image.width}x${image.height}, ${saved.sizeBytes} bytes in ${SystemClock.elapsedRealtime() - t0} ms")
            return saved
        }
    }

    /** Unlocks AF/AE after a capture attempt and returns to the repeating preview. */
    private fun restorePreview() {
        val s = session
        val builder = previewBuilder
        if (s != null && builder != null) {
            try {
                // Only undo the AF lock this capture took; a user's tap point / lock stays.
                if (captureTriggeredAf) {
                    builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_CANCEL)
                    s.capture(builder.build(), null, cameraHandler)
                    builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
                    captureTriggeredAf = false
                }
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
        pending.releaseRaw()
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
        "settings" to appliedSettings(),
        "rawWidth" to sessionPlan.rawSize?.width,
        "rawHeight" to sessionPlan.rawSize?.height,
        "poseAnalysis" to (sessionPlan.analysisSize != null),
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
        private const val EXPOSURE_EVENT_INTERVAL_MS = 250L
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
