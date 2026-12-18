package com.hghub.nsh.preview

import java.net.URI
import java.util.Locale

internal object PublicLink {
    // The OS owns network and DNS after ACTION_VIEW. Do not hand another app
    // HPP bearer-like media paths, credentials, private literals or schemes.
    fun parse(raw: String): String? = runCatching {
        require(raw.length in 1..8192 && raw.none { it.isISOControl() })
        val uri=URI(raw)
        val host=requireNotNull(uri.host).lowercase(Locale.ROOT).trimEnd('.')
        require(uri.scheme=="https" && uri.rawUserInfo==null && uri.port in setOf(-1,443))
        require(host.substringAfterLast('.').matches(Regex("(?:[a-z]{2,63}|xn--[a-z0-9-]{1,59})")))
        require(host.contains('.') && host.any { it in 'a'..'z' } && host.all { it.isLetterOrDigit() || it=='.' || it=='-' })
        require(listOf(".localhost",".local",".internal",".lan",".home",".test",".invalid").none(host::endsWith))
        uri.toASCIIString()
    }.getOrNull()
}
