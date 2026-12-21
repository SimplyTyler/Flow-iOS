package io.github.aedev.flow.data.shorts

// Kotlin/JS equivalent of JVM Map.merge for the non-null channel counts in spreadChannels.
internal fun MutableMap<String, Int>.merge(key: String, value: Int, combine: (Int, Int) -> Int): Int? {
    val next = this[key]?.let { combine(it, value) } ?: value
    this[key] = next
    return next
}
