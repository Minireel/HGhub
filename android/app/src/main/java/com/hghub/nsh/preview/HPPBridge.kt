package com.hghub.nsh.preview

import android.app.Activity
import android.content.Context
import android.media.MediaCodecList
import android.os.Build
import android.os.Handler
import androidx.annotation.Keep
import androidx.webkit.WebViewFeature
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

@Keep
internal class HPPBridge(
    private val activity: Activity,
    private val documents: Documents,
    private val login: LoginController,
) {
    private val pool = pool(6, 32)
    private val control = pool(1, 16)
    private val lock = Any()
    @Volatile private var disposed = false
    private var started = false
    private val main = Handler(activity.mainLooper)
    private val support by lazy {
        Build.VERSION.SDK_INT >= 28 &&
            runCatching { WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO) }.getOrDefault(false)
    }
    private val codecs by lazy {
        val types = runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
                .filterNot { it.isEncoder }.flatMap { it.supportedTypes.toList() }.toSet()
        }.getOrDefault(emptySet())
        JSONArray(listOf("h264" to "video/avc", "hevc" to "video/hevc", "av1" to "video/av01")
            .filter { it.second in types }.map { it.first })
    }

    fun invoke(command: String, args: JSONObject, result: (JSONObject) -> Unit) {
        // Cancellation does not line up behind a pending plugin call, SAF read or HTTPS login.
        val executor = if (command == "hpp_manage" && args.optString("action") == "cancel") control else pool
        try {
            executor.execute {
                val response = try {
                    if (disposed) fail("CANCELLED", "应用已关闭")
                    else if (command == "media_capabilities") ok(JSONObject().put("codecs", codecs)
                        .put("formats", JSONArray(listOf("hls", "progressive"))))
                    else {
                        val request = JSONObject().put("command", command).put("args", args).toString()
                        if (request.length > 16 * 1024 * 1024) fail("INVALID_ARGUMENT", "请求超过 16 MiB，请分批导入")
                        else prepare() ?: JSONObject(dispatch(request))
                    }
                } catch (_: LinkageError) {
                    fail("UNSUPPORTED", "此安装包缺少当前设备的插件服务")
                } catch (_: Exception) {
                    fail("INTERNAL", "安卓插件服务未能完成本次操作")
                }
                main.post { if (!disposed) result(response) }
            }
        } catch (_: RejectedExecutionException) {
            result(fail("RATE_LIMITED", "插件服务正忙，请稍后重试"))
        }
    }

    private fun prepare(): JSONObject? = synchronized(lock) {
        if (disposed) return@synchronized fail("CANCELLED", "应用已关闭")
        if (started) return@synchronized null
        System.loadLibrary("hghub_nsh_android")
        val reply = JSONObject(create(activity.applicationContext,
            File(activity.filesDir, "nsh-host").absolutePath, this, support))
        started = reply.optBoolean("ok")
        if (started) null else reply
    }

    fun close() {
        disposed = true
        pool.shutdownNow()
        control.shutdownNow()
        Thread({
            synchronized(lock) { if (started) { destroy(); started = false } }
        }, "hpp-close").start()
    }

    // Calls from HPP's JNI adapter, not from a WebView or the NSH runtime.
    fun readDocument(uri: String, limit: Int): ByteArray = documents.read(uri, limit)
    fun resolveDocument(base: String, reference: String): String = documents.resolve(base, reference)
    fun loginBridge(command: String, id: String, args: String): String = login.exchange(command,id,args)

    companion object {
        @JvmStatic private external fun create(app: Context, root: String, callbacks: HPPBridge, login: Boolean): String
        @JvmStatic private external fun dispatch(request: String): String
        @JvmStatic private external fun destroy()
        private fun pool(n: Int, queue: Int) = ThreadPoolExecutor(n,n,0,TimeUnit.SECONDS,
            ArrayBlockingQueue(queue), { r -> Thread(r, "hpp-android") })
        fun ok(value: Any? = null) = JSONObject().put("ok", true).put("data", value ?: JSONObject.NULL)
        fun fail(code: String, message: String) = JSONObject().put("ok", false)
            .put("error", JSONObject().put("code", code).put("message", message))
    }
}
