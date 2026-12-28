// JNI face of the engine's C interface. Text crosses as UTF-8 byte arrays, because JNI strings use a different encoding.
#include <jni.h>
#include <stdlib.h>
#include <string.h>

typedef void (*laydio_callback)(void *context, int ok, const char *json);
extern void laydio_start(const char *data_directory, const char *certificates);
extern void laydio_pump(void);
extern void laydio_sources(void *context, laydio_callback callback);
extern void laydio_set_source(const char *id, int enabled);
extern void laydio_search(const char *query, void *context, laydio_callback callback);
extern void laydio_stream(const char *track_json, void *context, laydio_callback callback);
extern void laydio_call(const char *method, const char *arguments, void *context, laydio_callback callback);

static JavaVM *vm;

jint JNI_OnLoad(JavaVM *loaded, void *reserved) {
    vm = loaded;
    return JNI_VERSION_1_6;
}

static char *text(JNIEnv *env, jbyteArray bytes) {
    jsize n = (*env)->GetArrayLength(env, bytes);
    char *out = calloc((size_t)n + 1, 1);
    (*env)->GetByteArrayRegion(env, bytes, 0, n, (jbyte *)out);
    return out;
}

// Runs on the main thread, inside laydio_pump.
static void reply(void *context, int ok, const char *json) {
    JNIEnv *env;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) return;
    jobject callback = (jobject)context;
    jclass type = (*env)->GetObjectClass(env, callback);
    jmethodID method = (*env)->GetMethodID(env, type, "reply", "(Z[B)V");
    jsize n = (jsize)strlen(json);
    jbyteArray bytes = method ? (*env)->NewByteArray(env, n) : NULL;
    if (bytes) {
        (*env)->SetByteArrayRegion(env, bytes, 0, n, (const jbyte *)json);
        (*env)->CallVoidMethod(env, callback, method, ok ? JNI_TRUE : JNI_FALSE, bytes);
        (*env)->DeleteLocalRef(env, bytes);
    }
    // A handler that threw must not leave the exception pending: the next JNI call in this pump would abort the process.
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
    }
    (*env)->DeleteLocalRef(env, type);
    (*env)->DeleteGlobalRef(env, callback);
}

#define ENGINE(name) Java_com_laydio_music_Native_##name

JNIEXPORT void JNICALL ENGINE(start)(JNIEnv *env, jobject self, jbyteArray directory, jbyteArray certificates) {
    char *d = text(env, directory), *c = text(env, certificates);
    laydio_start(d, c);
    free(d);
    free(c);
}

JNIEXPORT void JNICALL ENGINE(pump)(JNIEnv *env, jobject self) { laydio_pump(); }

JNIEXPORT void JNICALL ENGINE(sources)(JNIEnv *env, jobject self, jobject callback) {
    laydio_sources((*env)->NewGlobalRef(env, callback), reply);
}

JNIEXPORT void JNICALL ENGINE(setSource)(JNIEnv *env, jobject self, jbyteArray id, jboolean enabled) {
    char *s = text(env, id);
    laydio_set_source(s, enabled ? 1 : 0);
    free(s);
}

JNIEXPORT void JNICALL ENGINE(search)(JNIEnv *env, jobject self, jbyteArray query, jobject callback) {
    char *q = text(env, query);
    laydio_search(q, (*env)->NewGlobalRef(env, callback), reply);
    free(q);
}

JNIEXPORT void JNICALL ENGINE(stream)(JNIEnv *env, jobject self, jbyteArray track, jobject callback) {
    char *t = text(env, track);
    laydio_stream(t, (*env)->NewGlobalRef(env, callback), reply);
    free(t);
}

JNIEXPORT void JNICALL ENGINE(call)(JNIEnv *env, jobject self, jbyteArray method, jbyteArray arguments, jobject callback) {
    char *m = text(env, method), *a = text(env, arguments);
    laydio_call(m, a, (*env)->NewGlobalRef(env, callback), reply);
    free(m);
    free(a);
}
