use jni::objects::{GlobalRef, JObject};
use jni::sys::{jboolean, JNI_FALSE, JNI_TRUE};
use jni::JNIEnv;
use std::sync::OnceLock;

static APPLICATION: OnceLock<GlobalRef> = OnceLock::new();

#[no_mangle]
pub extern "system" fn Java_com_hghub_hghub_MainActivity_initializeHpp(
    env: JNIEnv,
    _activity: JObject,
    application: JObject,
) -> jboolean {
    if APPLICATION.get().is_some() {
        return JNI_TRUE;
    }
    let (Ok(vm), Ok(application)) = (env.get_java_vm(), env.new_global_ref(application)) else {
        return JNI_FALSE;
    };
    APPLICATION.get_or_init(|| {
        // Retain the application reference for the lifetime of the process.
        unsafe {
            ndk_context::initialize_android_context(
                vm.get_java_vm_pointer().cast(),
                application.as_obj().as_raw().cast(),
            );
        }
        application
    });
    JNI_TRUE
}
