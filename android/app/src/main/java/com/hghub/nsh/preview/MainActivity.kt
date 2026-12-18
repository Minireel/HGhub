package com.hghub.nsh.preview

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import androidx.media3.common.util.UnstableApi
import com.longbridge.nsh.NshHostReply
import com.longbridge.nsh.NshView
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

@UnstableApi
class MainActivity : Activity() {
    private lateinit var shell: NshView
    private lateinit var docs: Documents
    private lateinit var login: LoginController
    private lateinit var bridge: HPPBridge
    private val players=mutableSetOf<NativeMedia>()
    private val files=Executors.newSingleThreadExecutor()
    private var chooser: NshHostReply?=null
    private var immersive=false
    private var foreground=false
    private var darkStatus=true
    private var darkNavigation=true
    private var previousOrientation: Int?=null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        darkStatus=(resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)!=Configuration.UI_MODE_NIGHT_NO
        darkNavigation=darkStatus
        docs=Documents(contentResolver)
        login=LoginController(this)
        bridge=HPPBridge(this,docs,login)
        shell=NshView(this)
        shell.setBackgroundColor(if (darkStatus) Color.rgb(15,17,23) else Color.rgb(253,250,247))
        shell.setParams(mapOf("platform" to "android","nativeMedia" to true,"preview" to true))
        shell.handle("hpp.invoke") { data, reply ->
            val request=when(data) {
                is JSONObject -> data
                is Map<*,*> -> JSONObject(data)
                else -> JSONObject()
            }
            val args=request.optJSONObject("args") ?: JSONObject()
            when (val command=request.optString("command")) {
                "pick_plugin_files" -> select(false,reply)
                "pick_plugin_directory" -> select(true,reply)
                "plugin_file_access" -> reply.resolve(HPPBridge.ok(docs.access()))
                "forget_plugin_files" -> { docs.clear(); reply.resolve(HPPBridge.ok(docs.access())) }
                "open_url", "open_external_media" -> openLink(args.optString("url"),command=="open_external_media",reply)
                "orientation" -> orient(args.optString("mode"),reply)
                "pip" -> {
                    val canPip=packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) &&
                        players.any { it.supportsPip() }
                    val entered=canPip && runCatching { enterPictureInPictureMode(PictureInPictureParams.Builder()
                        .setAspectRatio(Rational(16,9)).build()) }.getOrDefault(false)
                    reply.resolve(if (entered) HPPBridge.ok(true) else HPPBridge.fail("UNSUPPORTED","当前设备或播放状态不支持画中画"))
                }
                "system_bars" -> {
                    immersive=args.optBoolean("immersive",immersive)
                    darkStatus=args.optBoolean("darkStatus",args.optBoolean("dark",darkStatus))
                    darkNavigation=args.optBoolean("darkNavigation",args.optBoolean("dark",darkNavigation))
                    applyBars()
                    shell.setBackgroundColor(if (darkStatus) Color.rgb(15,17,23) else Color.rgb(253,250,247))
                    reply.resolve(HPPBridge.ok())
                }
                "quit" -> { reply.resolve(HPPBridge.ok()); finish() }
                // This operation is reachable only from the native player itself.
                "player.source" -> reply.resolve(HPPBridge.fail("UNSUPPORTED","播放资源只能由原生播放器取得"))
                else -> bridge.invoke(command,args) { reply.resolve(it) }
            }
        }
        shell.registerComponent("hghub.media") { context ->
            NativeMedia(context,bridge) { players.remove(it) }.also {
                players.add(it); it.foreground(foreground)
            }
        }
        // Embed the native root, not a WebView. Any WebView is confined to the login process.
        setContentView(shell)
        applyBars()
        shell.loadAssetBundle("nsh")
    }

    override fun onStart() {
        super.onStart()
        foreground=true
        players.toList().forEach { it.foreground(true) }
        shell.send("android.lifecycle",mapOf("active" to true))
    }
    override fun onStop() {
        foreground=false
        players.toList().forEach { it.foreground(isInPictureInPictureMode) }
        shell.send("android.lifecycle",mapOf("active" to isInPictureInPictureMode))
        super.onStop()
    }
    override fun onDestroy() {
        chooser?.resolve(HPPBridge.fail("CANCELLED","文件选择已取消"))
        chooser=null
        login.dispose()
        shell.destroy()
        bridge.close()
        files.shutdownNow()
        super.onDestroy()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip,config)
        if (::shell.isInitialized) {
            players.toList().forEach { it.foreground(foreground || inPip) }
            shell.send("android.pip",mapOf("active" to inPip))
        }
    }

    override fun onConfigurationChanged(next: Configuration) {
        super.onConfigurationChanged(next)
        applyBars()
    }

    @Deprecated("Android 8+ compatibility")
    override fun onBackPressed() {
        // NSH consumes its dialogs and navigation stacks first. The app's
        // own fullscreen/tab back path only sees events the view did not consume.
        if (!shell.handleBack()) shell.send("android.back",null)
    }

    private fun select(tree: Boolean, reply: NshHostReply) {
        if (chooser!=null) { reply.resolve(HPPBridge.fail("RATE_LIMITED","请先退出正在打开的文件选择器"));return }
        val intent=if (tree) Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        else Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        chooser=reply
        try { startActivityForResult(intent,if (tree) TREE else FILES) }
        catch (_: ActivityNotFoundException) {
            chooser=null;reply.resolve(HPPBridge.fail("UNSUPPORTED","系统未安装可用的文件选择器"))
        }
    }

    @Deprecated("Android 8+ compatibility")
    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request,result,data)
        if (request==LoginController.REQUEST) {login.result(result);return}
        if (request!=FILES && request!=TREE) return
        val reply=chooser ?: return
        chooser=null
        if (result!=RESULT_OK || data==null) {
            reply.resolve(HPPBridge.ok(if (request==TREE) JSONObject().put("files",JSONArray()) else JSONArray()))
            return
        }
        files.execute {
            val response=try {
                if (request==TREE) {
                    val uri=requireNotNull(data.data)
                    HPPBridge.ok(JSONObject().put("files",JSONArray(docs.selectTree(uri).map { JSONObject(it) })))
                } else {
                    val uris=mutableListOf<Uri>()
                    data.data?.let { uris.add(it) }
                    data.clipData?.let { items ->
                        require(items.itemCount<=100)
                        repeat(items.itemCount) { items.getItemAt(it).uri?.let(uris::add) }
                    }
                    HPPBridge.ok(JSONArray(docs.selectFiles(uris)))
                }
            } catch (_: Exception) {
                HPPBridge.fail("INVALID_ARGUMENT","无法读取所选文件；请在系统选择器重新授权，或选择更小的目录")
            }
            runOnUiThread { if (!isDestroyed) reply.resolve(response) }
        }
    }

    private fun openLink(raw: String, video: Boolean, reply: NshHostReply) {
        val normalized = PublicLink.parse(raw)
        if (normalized==null) {reply.resolve(HPPBridge.fail("INVALID_ARGUMENT","只允许打开不含凭据的公开 HTTPS 链接"));return}
        val intent=Intent(Intent.ACTION_VIEW)
        if (video) intent.setDataAndType(Uri.parse(normalized),"video/*")
        else intent.setData(Uri.parse(normalized)).addCategory(Intent.CATEGORY_BROWSABLE)
        try { startActivity(intent); reply.resolve(HPPBridge.ok()) }
        catch (_: ActivityNotFoundException) { reply.resolve(HPPBridge.fail("UNSUPPORTED","找不到可打开此链接的应用")) }
    }

    private fun orient(mode: String, reply: NshHostReply) {
        when (mode) {
            "landscape" -> {
                if (previousOrientation==null) previousOrientation=requestedOrientation
                requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                immersive=true
            }
            "portrait" -> {
                if (previousOrientation==null) previousOrientation=requestedOrientation
                requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                immersive=false
            }
            "system" -> {
                requestedOrientation=previousOrientation ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                previousOrientation=null;immersive=false
            }
            else -> { reply.resolve(HPPBridge.fail("INVALID_ARGUMENT","屏幕方向无效"));return }
        }
        applyBars()
        reply.resolve(HPPBridge.ok())
    }

    @Suppress("DEPRECATION")
    private fun applyBars() {
        val darkSurface=Color.rgb(15,17,23)
        val lightSurface=Color.rgb(253,250,247)
        // Give bars their own solid background and contrast, including 3-button
        // mode. NSH consumes safe-area and IME insets from its own embedded view.
        window.statusBarColor=if (darkStatus) darkSurface else lightSurface
        window.navigationBarColor=if (darkNavigation) darkSurface else lightSurface
        if (Build.VERSION.SDK_INT>=28) {
            val attrs=window.attributes
            attrs.layoutInDisplayCutoutMode=WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER
            window.attributes=attrs
        }
        if (Build.VERSION.SDK_INT>=30) {
            window.setDecorFitsSystemWindows(true)
            window.insetsController?.let {
                val light=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                val status=if (darkStatus) 0 else WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                val nav=if (darkNavigation) 0 else WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                it.setSystemBarsAppearance(status or nav,light)
                it.systemBarsBehavior=WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                if (immersive) it.hide(WindowInsets.Type.systemBars()) else it.show(WindowInsets.Type.systemBars())
            }
        } else {
            val status=if (darkStatus) 0 else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
            val nav=if (darkNavigation) 0 else View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
            val light=status or nav
            window.decorView.systemUiVisibility=light or if (immersive)
                View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY else 0
        }
    }

    companion object { private const val FILES=43; private const val TREE=44 }
}
