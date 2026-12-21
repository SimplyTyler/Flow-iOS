// SPDX-License-Identifier: GPL-3.0-only
package androidx.compose.ui.graphics

import kotlin.math.roundToInt

/** sRGB value adapter for FlowPalettes.kt and the Android mixColors function. */
data class Color(val red: Float, val green: Float, val blue: Float, val alpha: Float) {
    constructor(argb: Long) : this(
        ((argb shr 16) and 255).toFloat() / 255f,
        ((argb shr 8) and 255).toFloat() / 255f,
        (argb and 255).toFloat() / 255f,
        ((argb shr 24) and 255).toFloat() / 255f,
    )

    fun hex(): String {
        require(alpha == 1f) { "Flow's built-in colors must be opaque." }
        fun byte(value: Float) = (value * 255).roundToInt().toString(16).padStart(2, '0')
        return ("#" + byte(red) + byte(green) + byte(blue)).uppercase()
    }

    companion object {
        val Transparent = Color(0L)
    }
}
