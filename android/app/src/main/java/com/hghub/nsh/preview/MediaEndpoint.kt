package com.hghub.nsh.preview

import java.net.URI

/** Endpoint from HPP's active native_media_for_session, not from the plugin or view. */
internal data class MediaEndpoint(val port: Int, val sessionId: String, val version: Long) {
    fun permits(raw: String): Boolean = normalize(raw)?.let { uri ->
        uri.port==port && uri.rawPath.startsWith("/hpp/$sessionId/") &&
            uri.rawPath.substringAfterLast('/').matches(resource) && uri.rawQuery=="v=$version"
    } ?: false

    companion object {
        private val session=Regex("[A-Za-z0-9_-]{8,64}")
        private val resource=Regex("[0-9]{1,9}(\\.[a-zA-Z0-9]{1,12})?")
        private fun normalize(raw: String): URI? = runCatching {
            require(raw.length<=1024)
            val uri=URI(raw)
            require(uri.scheme=="http" && uri.host=="127.0.0.1" && uri.port in 1..65535)
            require(uri.rawUserInfo==null && uri.rawFragment==null &&
                uri.rawAuthority=="127.0.0.1:"+uri.port && uri.rawPath.count { it=='/' }==3)
            uri
        }.getOrNull()

        fun create(raw: String, id: String, version: Long): MediaEndpoint? {
            if (!session.matches(id) || version<0) return null
            val uri=normalize(raw) ?: return null
            return MediaEndpoint(uri.port,id,version).takeIf { it.permits(raw) }
        }
    }
}
