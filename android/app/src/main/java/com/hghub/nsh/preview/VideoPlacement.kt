package com.hghub.nsh.preview

internal data class VideoPlacement(val scaleX: Float, val scaleY: Float, val x: Float, val y: Float)

/** Maps a TextureView's default stretched frame back to the video's display aspect ratio. */
internal fun videoPlacement(
    width: Int, height: Int, aspect: Float, cover: Boolean, zoom: Float, panX: Float, panY: Float,
): VideoPlacement {
    val w = width.toFloat()
    val h = height.toFloat()
    val stretch = aspect / (w / h)
    val sx = (if (cover) maxOf(1f, stretch) else minOf(1f, stretch)) * zoom
    val sy = sx / stretch
    val boundX = (w * (sx - 1f)).coerceAtLeast(0f) / 2f
    val boundY = (h * (sy - 1f)).coerceAtLeast(0f) / 2f
    return VideoPlacement(sx, sy, panX.coerceIn(-boundX, boundX), panY.coerceIn(-boundY, boundY))
}
