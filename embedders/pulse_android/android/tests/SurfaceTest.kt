package io.pulse.embedder

fun main() {
    val cached = byteArrayOf(1, 2, 3, 4)
    check(frameForDisplay(0) { cached } === cached)
    check(frameForDisplay(1) { cached } === cached)
    check(frameForDisplay(-1) { error("failed pump") } == null)
    // Window point (240, 350), view origin (40, 50), resized to 800 x 400.
    check(engineCoordinate(200f, 800, 400) == 100.0)
    check(engineCoordinate(300f, 400, 300) == 225.0)
}
