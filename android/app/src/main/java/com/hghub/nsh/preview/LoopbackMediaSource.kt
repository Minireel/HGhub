package com.hghub.nsh.preview

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL

/**
 * The root, HLS segments, init segments and keys all travel through the same
 * validated loopback session. Do not use the system proxy or follow redirects;
 * HPP handles upstream transport, origin policy, cookies, redirects and Range.
 */
@UnstableApi
internal class LoopbackMediaSource(private val endpoint: MediaEndpoint) : BaseDataSource(true) {
    private var connection: HttpURLConnection?=null
    private var input: InputStream?=null
    private var uri: Uri?=null
    private var remaining=C.LENGTH_UNSET.toLong()
    private var started=false

    override fun open(spec: DataSpec): Long {
        val address=spec.uri.toString()
        if (!endpoint.permits(address) || spec.httpMethod!=DataSpec.HTTP_METHOD_GET || spec.httpBody!=null ||
            spec.position<0 || spec.length!=C.LENGTH_UNSET.toLong() && spec.length<=0) {
            throw IOException("媒体地址不属于当前播放会话")
        }
        transferInitializing(spec)
        try {
            val c=(URL(address).openConnection(Proxy.NO_PROXY) as HttpURLConnection).apply {
                requestMethod="GET"
                instanceFollowRedirects=false
                connectTimeout=8000
                readTimeout=15000
                setRequestProperty("Accept-Encoding","identity")
                useCaches=false
                if (spec.position>0 || spec.length!=C.LENGTH_UNSET.toLong()) {
                    val last=if (spec.length==C.LENGTH_UNSET.toLong()) "" else Math.addExact(spec.position,spec.length-1).toString()
                    setRequestProperty("Range","bytes="+spec.position+"-"+last)
                }
            }
            connection=c
            val code=c.responseCode
            if (code!=200 && code!=206) throw IOException("播放资源不可用（HTTP $code）")
            if (spec.position>0 && code!=206) throw IOException("媒体当前不支持定点读取")
            if (code==206) {
                val header=c.getHeaderField("Content-Range") ?: ""
                if (range.matchEntire(header)?.groupValues?.get(1)?.toLongOrNull()!=spec.position) {
                    throw IOException("媒体分段响应无效")
                }
            }
            remaining=if (spec.length!=C.LENGTH_UNSET.toLong()) spec.length
                else c.contentLengthLong.takeIf { it>=0 } ?: C.LENGTH_UNSET.toLong()
            input=c.inputStream
            uri=spec.uri
            started=true
            transferStarted(spec)
            return remaining
        } catch (e: Exception) {
            close()
            if (e is ArithmeticException) throw IOException("媒体范围超出限制")
            throw e
        }
    }

    override fun read(buffer: ByteArray, offset: Int, count: Int): Int {
        if (count==0) return 0
        if (remaining==0L) return C.RESULT_END_OF_INPUT
        val max=if (remaining==C.LENGTH_UNSET.toLong()) count else minOf(count.toLong(),remaining).toInt()
        val got=input?.read(buffer,offset,max) ?: C.RESULT_END_OF_INPUT
        if (got<0 && remaining>0) throw EOFException("媒体数据提前结束")
        if (got>0) {
            if (remaining!=C.LENGTH_UNSET.toLong()) remaining-=got
            bytesTransferred(got)
        }
        return got
    }

    override fun getUri(): Uri?=uri

    override fun close() {
        try { input?.close() }
        finally {
            input=null
            connection?.disconnect()
            connection=null
            uri=null
            remaining=C.LENGTH_UNSET.toLong()
            if (started) {
                started=false
                transferEnded()
            }
        }
    }

    companion object {
        private val range=Regex("bytes (\\d+)-\\d+/(?:\\d+|\\*)")
    }
}
