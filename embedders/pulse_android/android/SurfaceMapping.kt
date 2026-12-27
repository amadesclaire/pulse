package io.pulse.embedder

internal fun engineCoordinate(local: Float, viewExtent: Int, engineExtent: Int): Double =
    local.toDouble() * engineExtent / viewExtent

// An idle engine still owns the last raster. A new or resized surface needs
// those pixels even when the engine did not repaint on this request.
internal inline fun frameForDisplay(pumpResult: Int, copy: () -> ByteArray?): ByteArray? =
    if (pumpResult >= 0) copy() else null
