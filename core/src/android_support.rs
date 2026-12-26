//! Connects the core to the Android app: `NativeCore.kt` hands over the app
//! context that the audio output needs, and the core opens links through it.

use jni::objects::{GlobalRef, JObject, JValue};
use jni::JNIEnv;
use std::sync::OnceLock;

static CONTEXT: OnceLock<GlobalRef> = OnceLock::new();

/// Called once by `NativeCore.prepare`, before Flutter opens the core.
/// Khóa mã hóa phiên đăng nhập, do Kotlin mở bằng Android Keystore.
#[no_mangle]
pub extern "system" fn Java_stream_spytify_app_NativeCore_provideMasterKey(
    env: JNIEnv,
    _this: JObject,
    key: jni::objects::JByteArray,
) {
    if let Some(key) = env.convert_byte_array(&key).ok().and_then(|k| k.try_into().ok()) {
        crate::master_key::provide(key);
    }
}

#[no_mangle]
pub extern "system" fn Java_stream_spytify_app_NativeCore_init(
    env: JNIEnv,
    _this: JObject,
    context: JObject,
) {
    let (Ok(vm), Ok(global)) = (env.get_java_vm(), env.new_global_ref(&context)) else {
        return;
    };
    if CONTEXT.set(global).is_err() {
        return;
    }
    let context = CONTEXT.get().expect("just stored").as_obj().as_raw();
    // SAFETY: the VM outlives the process and CONTEXT keeps the reference alive.
    unsafe {
        ndk_context::initialize_android_context(vm.get_java_vm_pointer().cast(), context.cast());
    }
}

/// Opens `url` in the default browser.
pub fn open_url(url: &str) -> Result<(), String> {
    const FLAG_ACTIVITY_NEW_TASK: i32 = 0x1000_0000;
    let context = CONTEXT.get().ok_or("Android context is not ready")?;
    // SAFETY: the pointer was stored by `init` and stays valid.
    let vm = unsafe { jni::JavaVM::from_raw(ndk_context::android_context().vm().cast()) }
        .map_err(|e| e.to_string())?;
    let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
    let result = (|| -> jni::errors::Result<()> {
        let url = env.new_string(url)?;
        let uri = env
            .call_static_method(
                "android/net/Uri",
                "parse",
                "(Ljava/lang/String;)Landroid/net/Uri;",
                &[JValue::Object(&url)],
            )?
            .l()?;
        let action = env.new_string("android.intent.action.VIEW")?;
        let intent = env.new_object(
            "android/content/Intent",
            "(Ljava/lang/String;Landroid/net/Uri;)V",
            &[JValue::Object(&action), JValue::Object(&uri)],
        )?;
        env.call_method(
            &intent,
            "addFlags",
            "(I)Landroid/content/Intent;",
            &[JValue::Int(FLAG_ACTIVITY_NEW_TASK)],
        )?;
        env.call_method(
            context.as_obj(),
            "startActivity",
            "(Landroid/content/Intent;)V",
            &[JValue::Object(&intent)],
        )?;
        Ok(())
    })();
    if result.is_err() {
        let _ = env.exception_clear();
    }
    result.map_err(|e| e.to_string())
}
