package com.hghub.nsh.preview

// Runs on a plain JDK; no device, media retrieval, credentials or plugin code.
fun main() {
    val session="b194d6dd-691c-4186-afbc-3e64b011d680"
    val prefix="http://127.0.0.1:40001/hpp/$session"
    val endpoint=checkNotNull(MediaEndpoint.create("$prefix/0?v=0",session,0))
    check(endpoint.permits("$prefix/7.m3u8?v=0"))
    check(endpoint.permits("$prefix/8.m4s?v=0"))
    check(!endpoint.permits("$prefix/8.m4s?v=1"))
    check(!endpoint.permits("$prefix/8.m4s"))
    check(!endpoint.permits("$prefix/8.m4s?v=0#nested"))
    check(!endpoint.permits(prefix.replace(":40001",":40002")+"/0?v=0"))
    check(!endpoint.permits(prefix.replace("127.0.0.1","localhost")+"/0?v=0"))
    check(!endpoint.permits(prefix.replace("127.0.0.1","files.example")+"/0?v=0"))
    check(!endpoint.permits("$prefix/another/5?v=0"))
    check(!endpoint.permits(MediaEndpointTestAddress.otherSession))
    check(MediaEndpoint.create("$prefix/07.m3u8?v=8",session,8)!=null)
    check(PublicLink.parse("https://example.com/read")== "https://example.com/read")
    for (bad in listOf("http://example.com","https://127.0.0.1/a","https://127.0.0.0x1/a",
        "https://user@example.com/","https://api.example.internal/", "content://device/records",
        "https://media.example.com:8080/")) check(PublicLink.parse(bad)==null)
    check(PluginDocumentPaths.resolve(listOf("nested","list.json"),"../my-plugin.mjs")==listOf("my-plugin.mjs"))
    check(PluginDocumentPaths.resolve(listOf("嵌套","列表.json"),"模块/插件.js")==listOf("嵌套","模块","插件.js"))
    check(runCatching { PluginDocumentPaths.resolve(listOf("list.json"), "../outside.js") }.isFailure)
    check(runCatching { PluginDocumentPaths.resolve(listOf("list.json"),"/other.js") }.isFailure)
    println("AndroidBoundarySmoke: scope, HPP version 0 and refresh, destination and SAF path checks passed")
}

private object MediaEndpointTestAddress {
    const val otherSession="http://127.0.0.1:40001/hpp/another-test-session/0?v=0"
}
