package com.hghub.hghub

import android.app.Activity
import android.content.Intent
import android.os.*
import androidx.annotation.Keep
import androidx.webkit.WebViewFeature
import java.io.File
import java.util.UUID

@Keep
object LoginBridge {
    const val REQUEST = 0x4850
    private val main = Handler(Looper.getMainLooper())
    private var activity: MainActivity? = null
    private var active: Session? = null
    private class Session(val key: Long, val dir: File, val cache: File) {
        val id = UUID.randomUUID().toString()
        val owner = Binder()
        var control: Messenger? = null
        var cancelled = false
        var exited = false
        var result: Int? = null
    }

    fun attach(host: MainActivity): LoginBridge? {
        if (Build.VERSION.SDK_INT < 28 || !WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)) return null
        activity = host
        return this
    }

    fun detach(host: MainActivity) {
        if (activity !== host) return
        activity = null
        active?.let {
            it.cancelled = true
            it.result = Activity.RESULT_CANCELED
            close(it)
            finish(it)
        }
    }

    private external fun complete(key: Long, code: Int, payload: String?)

    @Suppress("DEPRECATION")
    fun open(key: Long, request: String, strict: Boolean) {
        main.post {
            val host = activity
            if (host == null || host.isFinishing) return@post complete(key, Activity.RESULT_CANCELED, null)
            if (active != null) return@post complete(key, 2, null)
            val session = Session(key, host.dataDir, host.cacheDir)
            val observer = object : ResultReceiver(main) {
                override fun onReceiveResult(resultCode: Int, data: Bundle?) {
                    val binder = requireNotNull(data?.getBinder("control"))
                    session.control = Messenger(binder)
                    try {
                        binder.linkToDeath({ main.post { session.exited = true; finish(session) } }, 0)
                    } catch (_: RemoteException) {
                        session.exited = true
                        finish(session)
                        return
                    }
                    if (session.cancelled) close(session)
                }
            }
            val extras = Bundle().apply { putBinder("owner", session.owner) }
            val intent = Intent(host, LoginWebViewActivity::class.java).putExtras(extras)
                .putExtra("session", session.id).putExtra("request", request)
                .putExtra("strict", strict).putExtra("ready", observer)
            active = session
            try {
                host.startActivityForResult(intent, REQUEST)
            } catch (error: RuntimeException) {
                active = null
                complete(key, 3, null)
            }
        }
    }

    fun cancel(key: Long) {
        main.post {
            active?.takeIf { it.key == key }?.let {
                it.cancelled = true
                close(it)
            }
        }
    }

    private fun close(session: Session) {
        try {
            session.control?.send(Message.obtain())
        } catch (_: RemoteException) {
            session.exited = true
            finish(session)
        }
    }

    fun result(code: Int) {
        val session = active ?: return
        session.result = code
        finish(session)
    }

    private fun finish(session: Session) {
        val code = session.result ?: return
        // Wait for process death before another login can create its WebView profile.
        if (active !== session || session.control != null && !session.exited) return
        active = null
        val snapshot = File(session.cache, "hpp-login-${session.id}.json")
        try {
            if (session.cancelled) complete(session.key, Activity.RESULT_CANCELED, null)
            else complete(session.key, code, if (code == Activity.RESULT_OK) snapshot.readText() else null)
        } catch (_: java.io.IOException) {
            complete(session.key, 3, null)
        } finally {
            snapshot.delete()
            val profile = File(session.dir, "app_webview_hpp-login-${session.id}")
            kotlin.concurrent.thread(name = "login-profile-cleanup") { profile.deleteRecursively() }
        }
    }
}
