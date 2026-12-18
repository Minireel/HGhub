package com.hghub.nsh.preview

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap

/** Only fresh, explicitly selected SAF grants, never a raw local path or an arbitrary provider URI. */
internal class Documents(private val resolver: ContentResolver) {
    private data class Location(val tree: Uri, val path: List<String>)
    private data class Child(val id: String, val name: String, val directory: Boolean)
    private val trees = ConcurrentHashMap<String, Location>()
    private val readable = ConcurrentHashMap.newKeySet<String>()

    fun access(): JSONObject = JSONObject()
        .put("localFiles",readable.size).put("directoryLists",trees.size)
        .put("scope","session").put("managedBy","android")

    fun clear() {
        readable.clear()
        trees.clear()
    }

    fun selectFiles(list: List<Uri>): List<String> {
        require(list.size <= 100) { "请分批导入，单次最多 100 个插件文件" }
        val uris = list.distinct().map {
            require(it.scheme == "content" && !it.authority.isNullOrBlank()) { "文件选择无效" }
            it.toString()
        }
        require(readable.size + uris.size <= 2000) { "本次运行的文件授权已满，请重开应用" }
        readable.addAll(uris)
        return uris
    }

    fun selectTree(tree: Uri): List<Map<String, String>> {
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree)) { "未取得目录授权" }
        val files = children(tree, DocumentsContract.getTreeDocumentId(tree))
            .filter { !it.directory && it.name.endsWith(".json", true) }.sortedBy { it.name }
        require(files.isNotEmpty()) { "该目录没有 JSON 插件列表" }
        require(files.size <= 500 && readable.size + files.size <= 2000) { "插件目录过大，请分批导入" }
        return files.map {
            val location = DocumentsContract.buildDocumentUriUsingTree(tree, it.id).toString()
            trees[location] = Location(tree, listOf(it.name))
            readable.add(location)
            mapOf("name" to it.name, "location" to location)
        }
    }

    fun resolve(base: String, ref: String): String {
        val location = trees[base] ?: throw SecurityException("请先选择列表所在目录并授权")
        val path = PluginDocumentPaths.resolve(location.path, ref)
        require(path.size <= 32)
        var parent = DocumentsContract.getTreeDocumentId(location.tree)
        for ((index, name) in path.withIndex()) {
            val matches = children(location.tree, parent).filter { it.name == name }
            require(matches.size == 1 && matches.single().directory == (index < path.lastIndex))
            parent = matches.single().id
        }
        val result = DocumentsContract.buildDocumentUriUsingTree(location.tree, parent).toString()
        require(readable.size < 2000 || result in readable)
        readable.add(result)
        return result
    }

    fun read(location: String, limit: Int): ByteArray {
        require(limit in 0..(2*1024*1024) && location in readable)
        val stream = resolver.openInputStream(Uri.parse(location)) ?: error("文件提供者未返回文件")
        stream.use {
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (output.size() <= limit) {
                val n = it.read(buffer,0,minOf(buffer.size,limit+1-output.size()))
                if (n <= 0) break
                output.write(buffer,0,n)
            }
            return output.toByteArray()
        }
    }

    private fun children(tree: Uri, parent: String): List<Child> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree,parent)
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        val result = mutableListOf<Child>()
        val cursor = resolver.query(uri,projection,null,null,null) ?: error("文件提供者未返回目录")
        cursor.use {
            while (it.moveToNext()) {
                require(result.size < 5000) { "授权目录条目过多" }
                result.add(Child(it.getString(0),it.getString(1),it.getString(2)==DocumentsContract.Document.MIME_TYPE_DIR))
            }
        }
        return result
    }
}
