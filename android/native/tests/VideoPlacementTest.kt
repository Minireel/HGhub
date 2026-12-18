package com.hghub.nsh.preview

import kotlin.math.abs

fun main() {
    fun close(actual: Float, expected: Float) = check(abs(actual - expected) < .02f) {
        "Expected $expected; got $actual"
    }
    fun fit(w: Int, h: Int, aspect: Float, cover: Boolean = false, zoom: Float = 1f) =
        videoPlacement(w, h, aspect, cover, zoom, 10000f, -10000f)

    val wide = 16f / 9f
    for ((w, h) in listOf(931 to 2048, 2048 to 931, 931 to 2048)) {
        val p = fit(w, h, wide)
        close(p.scaleX * w, minOf(w.toFloat(), h * wide))
        close(p.scaleY * h, minOf(h.toFloat(), w / wide))
        close(p.x, 0f); close(p.y, 0f)
    }

    val cover = fit(931, 2048, wide, cover = true)
    close(cover.scaleX * 931, 2048 * wide)
    close(cover.scaleY * 2048, 2048f)
    close(cover.x, (2048 * wide - 931) / 2)
    close(cover.y, 0f)

    val vertical = fit(2048, 931, 9f / 16f, zoom = 1.5f)
    close(vertical.scaleX * 2048, 931 * (9f / 16f) * 1.5f)
    close(vertical.scaleY * 931, 931 * 1.5f)
    close(vertical.x, 0f)
    close(vertical.y, -931 * .25f)
    println("VideoPlacement: contain rotation round trip, cover and vertical zoom passed")
}
