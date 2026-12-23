#include <jni.h>
#include <cstring>
#include <string>
#include "mk_core.h"

// 絵文字を壊さないよう、文字列は UTF-8 の byte[] で受け渡す
static jbyteArray bytes(JNIEnv *env, const char *s) {
  const jsize n = static_cast<jsize>(std::strlen(s));
  jbyteArray a = env->NewByteArray(n);
  if (a) env->SetByteArrayRegion(a, 0, n, reinterpret_cast<const jbyte *>(s));
  return a;
}
static std::string str(JNIEnv *env, jbyteArray a) {
  const jsize n = env->GetArrayLength(a);
  std::string s(n, '\0');
  env->GetByteArrayRegion(a, 0, n, reinterpret_cast<jbyte *>(&s[0]));
  return s;
}
#define E(h) reinterpret_cast<mk_engine *>(h)
#define FN(r, name) extern "C" JNIEXPORT r JNICALL Java_com_medikeypad_core_Native_##name

FN(jlong, create)(JNIEnv *env, jobject, jint fd, jlong off, jlong len, jbyteArray dir) { return reinterpret_cast<jlong>(mk_create_fd(fd, off, len, str(env, dir).c_str())); }
FN(void, destroy)(JNIEnv *, jobject, jlong h) { mk_destroy(E(h)); }
FN(void, setOption)(JNIEnv *, jobject, jlong h, jint o, jint v) { mk_set_option(E(h), o, v); }
FN(jint, loadWords)(JNIEnv *env, jobject, jlong h, jint slot, jbyteArray p) { return mk_load_words(E(h), slot, str(env, p).c_str()); }
FN(void, setMode)(JNIEnv *, jobject, jlong h, jint m) { mk_set_mode(E(h), m); }
FN(void, input)(JNIEnv *env, jobject, jlong h, jbyteArray s) { mk_input(E(h), str(env, s).c_str()); }
FN(jboolean, continues)(JNIEnv *env, jobject, jlong h, jbyteArray s) { return mk_continues(E(h), str(env, s).c_str()) != 0; }
FN(void, replaceLast)(JNIEnv *env, jobject, jlong h, jbyteArray s) { mk_replace_last(E(h), str(env, s).c_str()); }
FN(jboolean, modifyLast)(JNIEnv *, jobject, jlong h) { return mk_modify_last(E(h)) != 0; }
FN(jboolean, backspace)(JNIEnv *, jobject, jlong h) { return mk_backspace(E(h)) != 0; }
FN(void, moveRange)(JNIEnv *, jobject, jlong h, jint d) { mk_move_range(E(h), d); }
FN(jboolean, isComposing)(JNIEnv *, jobject, jlong h) { return mk_is_composing(E(h)) != 0; }
FN(void, clear)(JNIEnv *, jobject, jlong h) { mk_clear(E(h)); }
FN(jbyteArray, state)(JNIEnv *env, jobject, jlong h) { return bytes(env, mk_state(E(h))); }
FN(jbyteArray, select)(JNIEnv *env, jobject, jlong h, jint i) { return bytes(env, mk_select(E(h), i)); }
FN(jbyteArray, commitRaw)(JNIEnv *env, jobject, jlong h) { return bytes(env, mk_commit_raw(E(h))); }
FN(jbyteArray, undo)(JNIEnv *env, jobject, jlong h) { return bytes(env, mk_undo(E(h))); }
FN(jboolean, forget)(JNIEnv *, jobject, jlong h, jint i) { return mk_forget(E(h), i) != 0; }
FN(void, setBefore)(JNIEnv *env, jobject, jlong h, jbyteArray s) { mk_set_before(E(h), str(env, s).c_str()); }
FN(void, resetContext)(JNIEnv *, jobject, jlong h) { mk_reset_context(E(h)); }
FN(void, clearHistory)(JNIEnv *, jobject, jlong h) { mk_clear_history(E(h)); }
FN(jboolean, save)(JNIEnv *, jobject, jlong h) { return mk_save(E(h)) != 0; }
