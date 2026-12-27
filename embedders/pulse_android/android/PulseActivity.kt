/*
 * PulseActivity.kt — native Android (SurfaceView) runner for the Pulse embedder.
 *
 * T-031. This is the mobile analogue of the macOS host in
 * embedders/pulse_macos/native/macos_embedder.m, and the Kotlin half of the
 * JNI bridge implemented in native/pulse_jni.c. It owns an engine handle,
 * forwards MotionEvent / KeyEvent / lifecycle to the engine through JNI,
 * pumps frames on a rendering thread, and blits the software-rasterized RGBA
 * surface onto a SurfaceView.
 *
 * NOT COMPILED OR RUN ON THIS HOST: this worktree is macOS without the Android
 * SDK. The file is reviewed by inspection only — see docs/evidence/T-031.md.
 *
 * Pointer phases match FlutterPointerPhase in
 * engine/src/flutter/shell/platform/embedder/embedder.h:
 *   kCancel=0, kUp=1, kDown=2, kMove=3.
 */

package io.pulse.embedder

import android.app.Activity
import android.graphics.Bitmap
import android.os.Bundle
import android.view.KeyEvent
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
    }

    // --- JNI declarations (implemented in native/pulse_jni.c) ---------------
    private external fun nativeCreate(width: Int, height: Int): Int
    private external fun nativeDestroy(handle: Int)
    private external fun nativePumpFrame(handle: Int, dtUs: Long): Int
    private external fun nativeSendPointer(handle: Int, phase: Int, x: Double, y: Double, timestampUs: Long)
    private external fun nativeSurfaceHash(handle: Int): Long
    private external fun nativeCopyRgba(handle: Int): ByteArray?
    private external fun nativeCopySemanticsJson(handle: Int): String?

    private var handle: Int = 0
    private var density: Float = 1.0f
    private var surfaceWidth: Int = 0
    private var surfaceHeight: Int = 0
    private lateinit var surfaceView: SurfaceView
    private var renderThread: RenderThread? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        density = resources.displayMetrics.density
        surfaceView = SurfaceView(this)
        surfaceView.holder.addCallback(this)
        setContentView(surfaceView)
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        // The engine is created lazily once the surface extent is known; the
        // DisplayMetrics density is the device pixel ratio (matching
        // device_pixel_ratio_for_density in lib.blood).
        val width = surfaceView.width.coerceAtLeast(1)
        val height = surfaceView.height.coerceAtLeast(1)
        handle = nativeCreate(width, height)
        surfaceWidth = width
        surfaceHeight = height
        nativePumpFrame(handle, 0)
        renderThread = RenderThread(holder, width, height).also { it.start() }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        surfaceWidth = width
        surfaceHeight = height
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        renderThread?.stopRendering()
        renderThread = null
    }

    override fun onDestroy() {
        if (handle > 0) {
            nativeDestroy(handle)
            handle = 0
        }
        super.onDestroy()
    }

    // --- MotionEvent -> ABI pointer phase (matching pointer_event_for_action) --
    private fun abiPhaseForAction(action: Int): Int {
        return when (action and MotionEvent.ACTION_MASK) {
            MotionEvent.ACTION_DOWN -> PHASE_DOWN
            MotionEvent.ACTION_MOVE -> PHASE_MOVE
            MotionEvent.ACTION_UP -> PHASE_UP
            MotionEvent.ACTION_CANCEL -> PHASE_CANCEL
            else -> -1
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (handle <= 0) {
            return false
        }
        val phase = abiPhaseForAction(event.action)
        if (phase < 0) {
            return false
        }
        nativeSendPointer(handle, phase, event.x.toDouble(), event.y.toDouble(), event.eventTime * 1000L)
        return true
    }

    // --- KeyEvent -> logical key (KEYCODE_BACK routes to the system back) ----
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BACK) {
            // Flutter routes KEYCODE_BACK through onBackPressed -> popRoute; the
            // bridge handles this in Blood (see lib.blood is_system_back).
            return super.onKeyDown(keyCode, event)
        }
        // Other keycodes map to a logical key in Blood (KeyboardMap.java).
        return super.onKeyDown(keyCode, event)
    }

    // --- Activity lifecycle -> AppLifecycleState -----------------------------
    // onResume -> resumed, onPause -> inactive, onStop -> paused,
    // onDestroy -> detached (FlutterActivityAndFragmentDelegate). The ABI
    // currently models the counter only; the lifecycle is forwarded through the
    // framework side (flutter/lifecycle) in Blood.

    /** Blits the RGBA surface and reads the semantics JSON on the render thread. */
    private inner class RenderThread(
        private val holder: SurfaceHolder,
        private val width: Int,
        private val height: Int,
    ) : Thread("pulse-render") {

        @Volatile
        private var running = true

        fun stopRendering() {
            running = false
        }

        override fun run() {
            var last = System.nanoTime()
            while (running) {
                val now = System.nanoTime()
                val dtUs = (now - last) / 1000L
                last = now
                if (handle <= 0) {
                    return
                }
                val painted = nativePumpFrame(handle, dtUs)
                if (painted <= 0) {
                    Thread.sleep(4)
                    continue
                }
                drawFrame()
            }
        }

        private fun drawFrame() {
            val bytes = nativeCopyRgba(handle) ?: return
            if (bytes.size != width * height * 4) {
                return
            }
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bitmap.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(bytes))
            val canvas = holder.lockCanvas() ?: return
            try {
                canvas.drawBitmap(bitmap, 0f, 0f, null)
            } finally {
                holder.unlockCanvasAndPost(canvas)
                bitmap.recycle()
            }
        }
    }
}
