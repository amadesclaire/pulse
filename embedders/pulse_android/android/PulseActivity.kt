/*
 * PulseActivity.kt — native Android (SurfaceView) runner for the Pulse embedder.
 *
 * T-031. Mobile analogue of embedders/pulse_macos/native/macos_embedder.m and
 * the Kotlin half of the JNI bridge in native/pulse_jni.c. It owns one
 * `pulse_embedder_abi` engine handle, forwards the primary MotionEvent pointer,
 * pumps frames on a render thread, blits the software-rasterized RGBA surface
 * onto a SurfaceView, and gates frame production on the Activity lifecycle.
 *
 * NOT COMPILED OR RUN: this host has no JDK, no kotlinc and no Android NDK,
 * and `blood build --emit staticlib` does not target Android, so the ABI
 * cannot be linked into an APK yet. Reviewed by inspection only — see
 * docs/evidence/T-031.md.
 *
 * PARTIAL BRIDGE (temporary, follow-up T-031-F1): the T-025 ABI is a
 * counter-only replay log with no lifecycle, key, device-pixel-ratio, resize
 * or multi-pointer entry points. This runner therefore does NOT call the Blood
 * `pulse_android` bridge (`AndroidEmbedderHost`, `MotionTracker`, key mapping,
 * `class_name_for`); those are exercised headlessly in android_tests.blood.
 * Here:
 *   - lifecycle: onResume/onPause/onStop start/stop frame production; the
 *     engine-side AppLifecycleState is NOT updated.
 *   - keys: NOT forwarded (no ABI entry); KEYCODE_BACK falls through to the
 *     platform default (Activity finishes), unlike Flutter's goBack -> popRoute.
 *   - touches: only the first pointer is forwarded (ABI pointer id 1); other
 *     pointers are dropped explicitly rather than merged.
 *   - accessibility: no AccessibilityNodeProvider yet; the semantics JSON is
 *     available through nativeCopySemanticsJson.
 *
 * Pointer phases match FlutterPointerPhase in
 * engine/src/flutter/shell/platform/embedder/embedder.h:
 *   kCancel=0, kUp=1, kDown=2, kMove=3.
 */

package io.pulse.embedder

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Bundle
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView

class PulseActivity : Activity(), SurfaceHolder.Callback {

    companion object {
        init {
            System.loadLibrary("pulse_jni")
        }

        // FlutterPointerPhase (engine/src/flutter/shell/platform/embedder/embedder.h).
        const val PHASE_CANCEL = 0
        const val PHASE_UP = 1
        const val PHASE_DOWN = 2
        const val PHASE_MOVE = 3
        const val NO_POINTER = -1
    }

    // --- JNI declarations (implemented in native/pulse_jni.c) ---------------
    private external fun nativeCreate(width: Int, height: Int): Int
    private external fun nativeDestroy(handle: Int)
    private external fun nativePumpFrame(handle: Int, dtUs: Long): Int
    private external fun nativeSendPointer(handle: Int, phase: Int, x: Double, y: Double, timestampUs: Long): Int
    private external fun nativeSurfaceHash(handle: Int): Long
    private external fun nativeCopyRgba(handle: Int): ByteArray?
    private external fun nativeCopySemanticsJson(handle: Int): String?
    private external fun nativeThreadEnter(): Int
    private external fun nativeThreadLeave()

    /** Serializes every ABI call: the UI thread (touch) and render thread share the handle. */
    private val abiLock = Any()

    private var handle: Int = 0
    private var density: Float = 1.0f
    /** Engine extent in logical pixels (surface pixels / density); also the raster size. */
    private var engineWidth: Int = 0
    private var engineHeight: Int = 0
    private var primaryPointerId: Int = NO_POINTER
    private lateinit var surfaceView: SurfaceView
    private var renderThread: RenderThread? = null

    @Volatile private var resumed = false
    @Volatile private var needsPump = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // DisplayMetrics.density is the device pixel ratio
        // (device_pixel_ratio_for_density in lib.blood).
        density = resources.displayMetrics.density.takeIf { it.isFinite() && it > 0f } ?: 1.0f
        surfaceView = SurfaceView(this)
        surfaceView.setOnTouchListener { view, event ->
            forwardTouch(event, view.width, view.height)
        }
        surfaceView.holder.addCallback(this)
        setContentView(surfaceView)
    }

    // --- Activity lifecycle --------------------------------------------------
    // FlutterActivityAndFragmentDelegate: onResume -> resumed, onPause ->
    // inactive, onStop -> paused, onDestroy -> detached (Blood side:
    // ActivityEvent.to_lifecycle_state). The ABI has no lifecycle entry point,
    // so natively only frame production is started/stopped (the engine does
    // not produce frames unless resumed) and the engine is released on destroy.

    override fun onResume() {
        super.onResume()
        resumed = true
        needsPump = true
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    override fun onStop() {
        resumed = false
        super.onStop()
    }

    override fun onDestroy() {
        stopRenderThread()
        synchronized(abiLock) {
            if (handle > 0) {
                nativeDestroy(handle)
                handle = 0
            }
        }
        super.onDestroy()
    }

    // --- Surface -------------------------------------------------------------

    override fun surfaceCreated(holder: SurfaceHolder) {
        synchronized(abiLock) {
            if (handle <= 0) {
                // The ABI lays out and rasterizes in logical pixels.
                val w = (surfaceView.width / density).toInt().coerceAtLeast(1)
                val h = (surfaceView.height / density).toInt().coerceAtLeast(1)
                val created = nativeCreate(w, h)
                if (created <= 0) {
                    return
                }
                handle = created
                engineWidth = w
                engineHeight = h
            }
        }
        needsPump = true
        renderThread = RenderThread(holder).also { it.start() }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        // The ABI cannot resize an engine; the first extent is kept and the
        // bitmap is scaled into the new surface.
        needsPump = true
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        // Must not return while the render thread can still touch the surface
        // or the handle.
        stopRenderThread()
    }

    private fun stopRenderThread() {
        val t = renderThread ?: return
        renderThread = null
        t.stopRendering()
        var interrupted = false
        while (t.isAlive) {
            try {
                t.join()
            } catch (e: InterruptedException) {
                interrupted = true
            }
        }
        if (interrupted) {
            Thread.currentThread().interrupt()
        }
    }

    // --- MotionEvent -> ABI pointer (primary pointer only) -------------------
    // AndroidTouchProcessor.getPointerChangeForAction: DOWN/POINTER_DOWN -> down,
    // UP/POINTER_UP -> up, MOVE -> move, CANCEL -> cancel. The ABI has a single
    // pointer, so only the pointer that started the gesture is forwarded.

    private fun forwardTouch(event: MotionEvent, width: Int, height: Int): Boolean {
        if (width <= 0 || height <= 0) return false
        val masked = event.actionMasked
        val actionId = event.getPointerId(event.actionIndex)
        val phase: Int
        val index: Int
        when (masked) {
            MotionEvent.ACTION_DOWN -> {
                primaryPointerId = actionId
                phase = PHASE_DOWN
                index = event.actionIndex
            }
            MotionEvent.ACTION_POINTER_DOWN -> return true  // extra finger dropped
            MotionEvent.ACTION_MOVE -> {
                index = event.findPointerIndex(primaryPointerId)
                if (index < 0) return true
                phase = PHASE_MOVE
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                if (actionId != primaryPointerId) return true
                phase = PHASE_UP
                index = event.actionIndex
            }
            MotionEvent.ACTION_CANCEL -> {
                index = event.findPointerIndex(primaryPointerId).coerceAtLeast(0)
                phase = PHASE_CANCEL
            }
            else -> return false
        }
        if (phase == PHASE_UP || phase == PHASE_CANCEL) {
            primaryPointerId = NO_POINTER
        }
        synchronized(abiLock) {
            if (handle <= 0) return false
            // Invert drawBitmap's full-view stretch independently on each axis.
            val x = engineCoordinate(event.getX(index), width, engineWidth)
            val y = engineCoordinate(event.getY(index), height, engineHeight)
            nativeSendPointer(handle, phase, x, y, event.eventTime * 1000L)
        }
        needsPump = true
        return true
    }

    /** Pumps frames and blits the RGBA surface on its own thread. */
    private inner class RenderThread(private val holder: SurfaceHolder) : Thread("pulse-render") {

        @Volatile
        private var running = true

        fun stopRendering() {
            running = false
            interrupt()
        }

        override fun run() {
            // Register this foreign thread with the Blood runtime.
            nativeThreadEnter()
            try {
                loop()
            } finally {
                nativeThreadLeave()
            }
        }

        private fun loop() {
            var pending: ByteArray? = null
            var last = System.nanoTime()
            while (running) {
                val now = System.nanoTime()
                val dtUs = (now - last) / 1000L
                last = now
                // The T-025 ABI replays its whole op log on every pump, so the
                // runner pumps only after input until the ABI keeps a live
                // engine (T-031-F1). Frames stop while not resumed.
                if (!resumed || (!needsPump && pending == null)) {
                    try {
                        sleep(8)
                    } catch (e: InterruptedException) {
                        // stopRendering(); re-check running
                    }
                    continue
                }
                if (needsPump) {
                    needsPump = false
                    pending = synchronized(abiLock) {
                        if (handle <= 0) return
                        val painted = nativePumpFrame(handle, dtUs)
                        frameForDisplay(painted) { nativeCopyRgba(handle) }
                    }
                }
                val bytes = pending ?: continue
                // Retry a temporarily unavailable canvas without growing the ABI log.
                val canvas = holder.lockCanvas() ?: continue
                try {
                    drawFrame(canvas, bytes)
                    pending = null
                } finally {
                    holder.unlockCanvasAndPost(canvas)
                }
            }
        }

        private fun drawFrame(canvas: android.graphics.Canvas, bytes: ByteArray) {
            val w = engineWidth
            val h = engineHeight
            if (w <= 0 || h <= 0 || bytes.size != w * h * 4) {
                return
            }
            // ARGB_8888 is stored as R,G,B,A bytes in memory, matching RGBA8888.
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            try {
                bitmap.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(bytes))
                // Scale the logical-size raster up to the physical surface.
                canvas.drawBitmap(bitmap, null, Rect(0, 0, canvas.width, canvas.height), null)
            } finally {
                bitmap.recycle()
            }
        }
    }
}
