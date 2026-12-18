package com.hghub.nsh.preview

import android.graphics.Color
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.view.TextureView
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import com.longbridge.nsh.NshComponent
import com.longbridge.nsh.NshComponentContext
import org.json.JSONObject

/** Native Android view + Media3 decoder; NSH still owns the app's controls and progress UI. */
@UnstableApi
internal class NativeMedia(
    private val context: NshComponentContext,
    private val bridge: HPPBridge,
    private val removed: (NativeMedia)->Unit,
) : NshComponent {
    private val main=Handler(Looper.getMainLooper())
    private val view=FrameLayout(context.context)
    private val surface=TextureView(context.context)
    private val transform=Matrix()
    private var player: ExoPlayer?=null
    private var token: Session?=null
    private var generation=0L
    private var detached=false
    private var fitMode="contain"
    private var zoom=1f
    private var panX=0f
    private var panY=0f
    private var active=false
    private var paused=true
    private var muted=false
    private var volume=1f
    private var speed=1f
    private var loaded=false
    private var videoSize=VideoSize.UNKNOWN
    private data class Session(val id: String, val version: Long, val format: String)

    init {
        view.setBackgroundColor(Color.BLACK)
        surface.isOpaque=false // The contain transform leaves letterbox space.
        view.addView(surface,FrameLayout.LayoutParams(-1,-1))
        surface.addOnLayoutChangeListener { _,left,top,right,bottom,oldLeft,oldTop,oldRight,oldBottom ->
            if (right-left!=oldRight-oldLeft || bottom-top!=oldBottom-oldTop) fit()
        }
    }
    override fun view()=view

    override fun setProp(name: String, value: Any?) {
        if (detached) return
        when (name) {
            "source" -> {
                val data=value as? Map<*,*>
                val id=data?.get("sessionId") as? String
                val v=(data?.get("version") as? Number)?.toDouble()
                val format=data?.get("format") as? String
                val next=if (!id.isNullOrEmpty() && v!=null && v in 0.0..9007199254740991.0 &&
                    v==v.toLong().toDouble() && format in setOf("hls","progressive")) Session(id,v.toLong(),requireNotNull(format)) else null
                setSource(next)
            }
            "paused" -> { paused=value as? Boolean ?: true; actualPlayback() }
            "muted" -> { muted=value as? Boolean ?:false; actualPlayback() }
            "volume" -> { volume=number(value,0f,1f,1f); actualPlayback() }
            "fit" -> { fitMode=if (value=="cover") "cover" else "contain"; fit() }
            "viewport" -> {
                val v=value as? Map<*,*>
                zoom=number(v?.get("scale"),1f,6f,1f)
                val density=view.resources.displayMetrics.density
                panX=number(v?.get("x"),-4096f,4096f,0f)*density
                panY=number(v?.get("y"),-4096f,4096f,0f)*density
                fit()
            }
            "rate" -> {
                speed=number(value,.25f,4f,1f)
                player?.setPlaybackSpeed(speed)
            }
        }
    }

    override fun command(name: String, args: Any?) {
        if (name!="seek" || detached) return
        val sec=(args as? Number)?.toDouble() ?: return
        if (!sec.isFinite() || sec<0 || sec>Long.MAX_VALUE/1000.0) return
        val p=player ?: return
        if (!p.isCurrentMediaItemSeekable || p.isCurrentMediaItemLive) return
        p.seekTo((sec*1000).toLong().let { if (p.duration>0) minOf(it,p.duration) else it })
    }

    fun foreground(value: Boolean) { active=value; actualPlayback() }

    fun supportsPip(): Boolean = !detached && loaded && player!=null

    private fun number(value: Any?, min: Float, max: Float, fallback: Float) =
        (value as? Number)?.toFloat()?.takeIf { it.isFinite() }?.coerceIn(min,max) ?: fallback

    private fun actualPlayback() {
        player?.let {
            it.volume=if (muted) 0f else volume
            it.playWhenReady=active && !paused
            view.keepScreenOn=it.playWhenReady
        }
    }

    private fun setSource(next: Session?) {
        if (next==token) return
        generation++
        release()
        token=next
        if (next==null) return
        val key=generation
        bridge.invoke("player.source",JSONObject().put("sessionId",next.id).put("version",next.version)) { response ->
            if (detached || key!=generation || token!=next) return@invoke
            val data=response.optJSONObject("data")
            val url=data?.optString("url").orEmpty()
            val endpoint=MediaEndpoint.create(url,next.id,next.version)
            if (response.optBoolean("ok")!=true || endpoint==null || data==null ||
                data.optString("format")!=next.format || data.optLong("version",-1)!=next.version ||
                data.optString("sessionId")!=next.id) {
                emit("error", "message" to "播放资源已失效，请重试")
                return@invoke
            }
            try { play(endpoint,url,next,key) }
            catch (_: Exception) { release();emit("error","message" to "无法初始化安卓播放器") }
        }
    }

    private fun play(endpoint: MediaEndpoint,url: String,source: Session,key: Long) {
        val p=ExoPlayer.Builder(context.context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DataSource.Factory { LoopbackMediaSource(endpoint) }))
            .build()
        player=p
        p.setVideoTextureView(surface)
        p.setAudioAttributes(androidx.media3.common.AudioAttributes.DEFAULT, true)
        p.setPlaybackSpeed(speed)
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (detached || key!=generation) return
                emit("buffer","isBuffering" to (state==Player.STATE_BUFFERING))
                if (state==Player.STATE_READY && !loaded) {
                    loaded=true
                    emit("load","duration" to seconds(p.duration),"width" to p.videoSize.width,"height" to p.videoSize.height)
                }
                if (state==Player.STATE_ENDED) emit("end")
            }

            override fun onVideoSizeChanged(size: VideoSize) {
                if (detached || key!=generation) return
                videoSize=size;fit()
                if (size.width>0 && size.height>0) emit("size","width" to size.width,"height" to size.height)
            }

            override fun onRenderedFirstFrame() {
                if (!detached && key==generation) emit("firstFrame")
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (detached || key!=generation) return
                main.removeCallbacks(progress)
                if (isPlaying) main.post(progress)
            }

            override fun onPlayerError(error: PlaybackException) {
                if (!detached && key==generation) emit("error","message" to "安卓播放失败（"+error.errorCode+"）")
            }
        })
        val media=MediaItem.Builder().setMediaId(source.id+"."+source.version).setUri(url)
        // HPP may produce an extensionless path; extension sniffing is not sufficient.
        if (source.format=="hls") media.setMimeType(MimeTypes.APPLICATION_M3U8)
        p.setMediaItem(media.build())
        actualPlayback()
        p.prepare()
    }

    private fun seconds(ms: Long)=if (ms==C.TIME_UNSET || ms<0) 0.0 else ms/1000.0
    private val progress=object:Runnable {
        override fun run() {
            val p=player ?: return
            if (detached || !p.isPlaying || !active) return
            emit("progress","currentTime" to seconds(p.currentPosition),"duration" to seconds(p.duration),"bufferedSec" to seconds(p.bufferedPosition))
            main.postDelayed(this,200)
        }
    }
    private fun emit(event: String,vararg values: Pair<String,Any>) {
        val source=token ?: return
        val data=mutableMapOf<String,Any>("sessionId" to source.id,"version" to source.version)
        data.putAll(values)
        context.emit(event,data)
    }
    private fun fit() {
        val w=surface.width
        val h=surface.height
        if (w<=0 || h<=0) return
        val v=videoSize
        val aspect=if (v.width>0 && v.height>0) v.width*v.pixelWidthHeightRatio/v.height else w.toFloat()/h
        // NSH explicitly places its component. Keep the TextureView the full viewport;
        // resizing a child after layout can leave old measured dimensions during rotation.
        val fit=videoPlacement(w,h,aspect,fitMode=="cover",zoom,panX,panY)
        transform.setScale(fit.scaleX,fit.scaleY,w/2f,h/2f)
        transform.postTranslate(fit.x,fit.y)
        surface.setTransform(transform)
    }

    private fun release() {
        main.removeCallbacks(progress)
        player?.let { it.clearVideoTextureView(surface);it.release() }
        player=null;loaded=false;videoSize=VideoSize.UNKNOWN;view.keepScreenOn=false
        fit()
    }
    override fun destroy() {
        if (detached) return
        detached=true;generation++
        release();token=null;removed(this)
    }
}
