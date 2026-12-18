package com.hghub.nsh.preview

import android.app.Activity
import android.content.Intent
import android.os.Binder
import android.os.Bundle
import android.os.Handler
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import android.os.ResultReceiver
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Reuses the legacy login Activity in a private, cold :hpp_login process.
 * An unguessable per-call token plus Binder death keeps cancellation and cookies scoped.
 */
internal class LoginController(private val activity: Activity) {
    private val main = Handler(activity.mainLooper)
    private val lock = Any()
    private data class Session(val id: String, val owner: Binder = Binder()) {
        var control: Messenger? = null
        var exited = false
        var result: Int? = null
        var done: String? = null
        var cancelled = false
    }
    private var active: Session? = null
    private var disposed = false

    fun exchange(command: String, id: String, args: String): String = synchronized(lock) {
        if (disposed || runCatching { UUID.fromString(id).toString() }.getOrNull() != id)
            return@synchronized failure("CANCELLED","登录已关闭")
        when (command) {
            "open" -> {
                if (active != null) return@synchronized failure("RATE_LIMITED","请先关闭当前网页登录")
                if (args.length > 8192) return@synchronized failure("INVALID_ARGUMENT","登录参数无效")
                val session=Session(id); active=session
                main.post { open(session,args) }
                ""
            }
            "poll" -> active?.takeIf { it.id == id }?.let { s ->
                val result=s.done
                if (result != null) active=null
                result.orEmpty()
            } ?: failure("CANCELLED","登录已关闭")
            "close" -> {
                active?.takeIf { it.id==id }?.let { s ->
                    s.cancelled=true
                    if (s.done!=null) active=null else main.post { close(s) }
                }
                ""
            }
            else -> failure("UNSUPPORTED","网页登录不可用")
        }
    }

    @Suppress("DEPRECATION")
    private fun open(s: Session, request: String) = synchronized(lock) {
        if (disposed || s.cancelled || active !== s) {
            if (active===s) active=null
            return@synchronized
        }
        val observer = object : ResultReceiver(main) {
            override fun onReceiveResult(resultCode: Int, data: Bundle?) = synchronized(lock) {
                if (active !== s) return@synchronized
                val binder = data?.getBinder("control") ?: return@synchronized
                s.control=Messenger(binder)
                try {
                    binder.linkToDeath({
                        main.post {
                            synchronized(lock) {
                                s.exited=true; complete(s)
                                // A failed process may have died before Android returned the
                                // Activity result. Do not keep an abandoned login open forever.
                                main.postDelayed({ synchronized(lock) {
                                    if (active===s && s.result==null) {
                                        s.result=Activity.RESULT_CANCELED
                                        complete(s)
                                    }
                                } },1000)
                            }
                        }
                    },0)
                } catch (_: RemoteException) { s.exited=true; complete(s) }
                if (s.cancelled) close(s)
            }
        }
        val intent=Intent(activity,LoginWebViewActivity::class.java)
            .putExtras(Bundle().apply { putBinder("owner",s.owner) })
            .putExtra("session",s.id).putExtra("request",request).putExtra("ready",observer)
        try {
            activity.startActivityForResult(intent,REQUEST)
        } catch (_: RuntimeException) {
            s.done=failure("NETWORK","无法打开登录窗口")
        }
    }

    fun result(code: Int) = synchronized(lock) {
        active?.let { it.result=code; complete(it) }
    }
    fun dispose() = synchronized(lock) {
        disposed=true
        active?.let { it.cancelled=true; close(it) }
    }
    private fun close(s: Session) {
        try { s.control?.send(Message.obtain()) }
        catch (_: RemoteException) { s.exited=true; complete(s) }
    }
    private fun complete(s: Session) {
        val result=s.result ?: return
        if (active!==s || s.control!=null && !s.exited || s.done!=null) return
        val snapshot=File(activity.cacheDir,"hpp-login-"+s.id+".json")
        s.done=try {
            when {
                s.cancelled || result==Activity.RESULT_CANCELED -> failure("CANCELLED","登录已关闭")
                result!=Activity.RESULT_OK -> failure("NETWORK","网页登录失败")
                snapshot.length() !in 1..1048576L -> failure("NETWORK","网页登录结果无效")
                else -> HPPBridge.ok(JSONObject(snapshot.readText())).toString()
            }
        } catch (_: Exception) {
            failure("NETWORK","无法读取登录结果")
        } finally {
            snapshot.delete()
            val spare=File(activity.dataDir,"app_webview_hpp-login-"+s.id)
            Thread({ spare.deleteRecursively() },"hpp-login-cleanup").start()
        }
        if (s.cancelled) active=null
    }
    private fun failure(code: String, message: String) = HPPBridge.fail(code,message).toString()
    companion object { const val REQUEST=42 }
}
