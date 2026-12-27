/*
 * pulse_jni.c — native JNI bridge for the Pulse Android embedder (T-031).
 *
 * Wraps the C ABI exported by
 *   blood build pulse_embedder_abi --emit staticlib --emit-header
 * (see embedders/pulse_embedder_abi/verify_c_abi.sh) as JNI methods for
 * android/PulseActivity.kt. It creates an engine handle, forwards pointer
 * events, pumps frames, and copies the software-rasterized RGBA surface and
 * the semantics JSON back to Kotlin.
 *
 * NOT BUILT FOR ANDROID: this host has no Android NDK, and `blood build
 * --emit staticlib` does not target Android (`blood guide ffi`: "not Android"),
 * so the ABI cannot be linked into libpulse_jni.so yet. The file is
 * syntax-checked on macOS with host clang against a minimal JNI stub header
 * (see docs/evidence/T-031.md); it has not run on a device or emulator.
 *
 * Partial bridge (follow-up T-031-F1): only the ABI's counter-only entry
 * points are wrapped; there is no lifecycle, key or semantics-provider path.
 *
 * Pointer phases match FlutterPointerPhase in
 * engine/src/flutter/shell/platform/embedder/embedder.h:
 *   kCancel=0, kUp=1, kDown=2, kMove=3.
 */

#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "pulse_embedder_abi.h"

JNIEXPORT jint JNICALL
Java_io_pulse_embedder_PulseActivity_nativeCreate(JNIEnv *env, jobject thiz,
                                                  jint width, jint height) {
    (void)env;
    (void)thiz;
    return pulse_embedder_create((uint32_t)width, (uint32_t)height);
}

JNIEXPORT void JNICALL
Java_io_pulse_embedder_PulseActivity_nativeDestroy(JNIEnv *env, jobject thiz,
                                                   jint handle) {
    (void)env;
    (void)thiz;
    if (handle > 0) {
        pulse_embedder_destroy(handle);
    }
}

JNIEXPORT jint JNICALL
Java_io_pulse_embedder_PulseActivity_nativePumpFrame(JNIEnv *env, jobject thiz,
                                                     jint handle, jlong dtUs) {
    (void)env;
    (void)thiz;
    return pulse_embedder_pump_frame(handle, (int64_t)dtUs);
}

JNIEXPORT jint JNICALL
Java_io_pulse_embedder_PulseActivity_nativeSendPointer(JNIEnv *env, jobject thiz,
                                                       jint handle, jint phase,
                                                       jdouble x, jdouble y,
                                                       jlong timestampUs) {
    (void)env;
    (void)thiz;
    return pulse_embedder_send_pointer(handle, phase, x, y, (int64_t)timestampUs);
}

/* Register / unregister the calling (render) thread with the Blood runtime
 * (blood_thread_enter / blood_thread_leave from the generated header). */
JNIEXPORT jint JNICALL
Java_io_pulse_embedder_PulseActivity_nativeThreadEnter(JNIEnv *env, jobject thiz) {
    (void)env;
    (void)thiz;
    return blood_thread_enter();
}

JNIEXPORT void JNICALL
Java_io_pulse_embedder_PulseActivity_nativeThreadLeave(JNIEnv *env, jobject thiz) {
    (void)env;
    (void)thiz;
    blood_thread_leave();
}

JNIEXPORT jlong JNICALL
Java_io_pulse_embedder_PulseActivity_nativeSurfaceHash(JNIEnv *env, jobject thiz,
                                                       jint handle) {
    (void)env;
    (void)thiz;
    return (jlong)pulse_embedder_surface_hash(handle);
}

/* Copy the RGBA surface. Returns NULL on failure; the caller sizes the bitmap. */
JNIEXPORT jbyteArray JNICALL
Java_io_pulse_embedder_PulseActivity_nativeCopyRgba(JNIEnv *env, jobject thiz,
                                                    jint handle) {
    (void)thiz;
    int32_t need = pulse_embedder_copy_rgba(handle, NULL, 0);
    if (need <= 0) {
        return NULL;
    }
    jbyteArray out = (*env)->NewByteArray(env, need);
    if (out == NULL) {
        return NULL;
    }
    jbyte *buf = (*env)->GetByteArrayElements(env, out, NULL);
    if (buf == NULL) {
        return NULL;
    }
    int32_t got = pulse_embedder_copy_rgba(handle, (uint8_t *)buf, (size_t)need);
    (*env)->ReleaseByteArrayElements(env, out, buf, 0);
    return got == need ? out : NULL;
}

/* Copy the semantics JSON as a NUL-terminated Java string (the JSON is ASCII). */
JNIEXPORT jstring JNICALL
Java_io_pulse_embedder_PulseActivity_nativeCopySemanticsJson(JNIEnv *env, jobject thiz,
                                                             jint handle) {
    (void)thiz;
    int32_t need = pulse_embedder_copy_semantics_json(handle, NULL, 0);
    if (need <= 0) {
        return NULL;
    }
    char *buf = (char *)malloc((size_t)need + 1);
    if (buf == NULL) {
        return NULL;
    }
    int32_t got = pulse_embedder_copy_semantics_json(handle, (uint8_t *)buf, (size_t)need);
    if (got != need) {
        free(buf);
        return NULL;
    }
    buf[need] = '\0';
    jstring out = (*env)->NewStringUTF(env, buf);
    free(buf);
    return out;
}
