#include <chromaprint.h>
#include <jni.h>

namespace {
ChromaprintContext* context(jlong handle) {
    return reinterpret_cast<ChromaprintContext*>(handle);
}
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_example_symphonium_1clone_AudioFingerprint_nativeStart(
    JNIEnv*, jobject, jint sampleRate, jint channels) {
    auto* fingerprint = chromaprint_new(CHROMAPRINT_ALGORITHM_DEFAULT);
    if (fingerprint == nullptr) return 0;
    if (!chromaprint_start(fingerprint, sampleRate, channels)) {
        chromaprint_free(fingerprint);
        return 0;
    }
    return reinterpret_cast<jlong>(fingerprint);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_example_symphonium_1clone_AudioFingerprint_nativeFeed(
    JNIEnv* env, jobject, jlong handle, jobject buffer, jint offset, jint samples) {
    const auto* data = static_cast<const char*>(env->GetDirectBufferAddress(buffer));
    const auto capacity = env->GetDirectBufferCapacity(buffer);
    if (data == nullptr || capacity < 0 || offset < 0 || samples < 0 ||
        offset % sizeof(int16_t) != 0 ||
        offset + static_cast<jlong>(samples) * 2 > capacity) {
        return JNI_FALSE;
    }
    return chromaprint_feed(context(handle), reinterpret_cast<const int16_t*>(data + offset), samples)
        ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_example_symphonium_1clone_AudioFingerprint_nativeFinish(
    JNIEnv* env, jobject, jlong handle) {
    auto* fingerprint = context(handle);
    if (!chromaprint_finish(fingerprint)) return nullptr;
    int size = 0;
    if (!chromaprint_get_raw_fingerprint_size(fingerprint, &size) || size == 0) return nullptr;
    char* encoded = nullptr;
    if (!chromaprint_get_fingerprint(fingerprint, &encoded)) return nullptr;
    jstring result = env->NewStringUTF(encoded);
    chromaprint_dealloc(encoded);
    return result;
}

extern "C" JNIEXPORT void JNICALL
Java_com_example_symphonium_1clone_AudioFingerprint_nativeFree(
    JNIEnv*, jobject, jlong handle) {
    chromaprint_free(context(handle));
}
