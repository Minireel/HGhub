
package com.hghub.nsh.preview

// Standalone Linux JVM driver for the same .so source. Do not include in APK.
class HPPBridge {
    fun readDocument(uri: String, limit: Int): ByteArray {
        check(uri=="content://selected/test-plugin" && limit>=source.length)
        return source.toByteArray(Charsets.UTF_8)
    }
    fun resolveDocument(base: String, ref: String): String = error("unexpected directory lookup")
    fun loginBridge(command: String, id: String, args: String): String = error("unexpected login")
    companion object {
        @JvmStatic external fun create(app: Any, dir: String, bridge: HPPBridge, login: Boolean): String
        @JvmStatic external fun dispatch(command: String): String
        @JvmStatic external fun destroy()
        const val source="export const meta={id:'fixture.native',name:'测试 HPP',version:'1.0.0',protocol:1}; export default hg=>({media:{getDetail(){},resolvePlayback(){}},search:{async search({query}){return await Promise.resolve({items:[{id:'x',title:'回调 '+query}]})}}});"
    }
}

fun main(args: Array<String>) {
    require(args.size==2)
    System.load(args[0])
    val create=HPPBridge::create
    val native=HPPBridge()
    fun call(command: String, arguments: String="{}"): String =
        HPPBridge.dispatch("{\"command\":\"$command\",\"args\":$arguments}")
    fun hpp(action: String, params: String="{}"): String = call("hpp_manage","{\"action\":\"$action\",\"params\":$params}")
    fun ok(result: String): String { check(result.contains("\"ok\":true")) { result };return result }
    ok(create(Any(),args[1],native,false))
    try {
        check(ok(call("app_boot")).contains("\"strict_security\":true"))
        ok(hpp("host.media.configure","{\"codecs\":[\"h264\"],\"formats\":[\"hls\",\"progressive\"]}"))
        check(hpp("distribution.preview","{\"requestId\":\"invalid-path-test\",\"locations\":[\"/outside-fixture\"]}")
            .contains("\"code\":\"INVALID_ARGUMENT\""))
        check(ok(hpp("distribution.preview","{\"requestId\":\"selected-uri-test\",\"locations\":[\"content://selected/test-plugin\"]}"))
            .contains("fixture.native"))
        ok(hpp("import","{\"code\":\"${HPPBridge.source}\"}"))
        val found=ok(hpp("call","{\"id\":\"fixture.native\",\"method\":\"search.search\",\"requestId\":\"search-native-test\",\"args\":{\"query\":\"中文\"}}"))
        check(found.contains("回调 中文"))
        ok(call("prefs_set","{\"key\":\"theme\",\"value\":\"dark\"}"))
        check(ok(call("prefs_get")).contains("\"theme\":\"dark\""))
        check(call("player.source","{\"sessionId\":\"not-a-media-session\",\"version\":0}").contains("\"code\":\"NOT_FOUND\""))
        check(call("player.source","{\"sessionId\":\"not-a-media-session\"}").contains("\"code\":\"INVALID_ARGUMENT\""))
    } finally {
        HPPBridge.destroy()
    }
    check(call("app_boot").contains("\"code\":\"CANCELLED\""))
    ok(create(Any(),args[1],native,false))
    check(ok(call("prefs_get")).contains("\"theme\":\"dark\""))
    check(ok(hpp("list")).contains("fixture.native"))
    HPPBridge.destroy()
    println("JvmHppSmoke: JNI, prior HPP protocol, QuickJS promises, scoped document import, atomic preferences and shutdown passed")
}
