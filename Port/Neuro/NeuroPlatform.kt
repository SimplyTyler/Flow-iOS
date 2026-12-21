package io.github.aedev.flow.data.recommendation

/** JSCore equivalents of the JVM Unicode and dictionary primitives used by Flow. */
internal val markCategories = setOf(
    CharCategory.NON_SPACING_MARK,
    CharCategory.COMBINING_SPACING_MARK,
    CharCategory.ENCLOSING_MARK,
)

internal object PlatformWordBreaker : WordBreaker {
    private val breaker: dynamic = js(
        "typeof Intl !== 'undefined' && typeof Intl.Segmenter === 'function' " +
            "? new Intl.Segmenter('und', {granularity: 'word'}) : null"
    )

    override fun split(chunk: String): List<String> {
        if (breaker == null) return chunk.map { it.toString() }
        val parts: Array<dynamic> = js("Array").from(breaker.segment(chunk))
        return parts.map { it.segment as String }
    }
}

internal object Character {
    enum class UnicodeScript {
        HAN, HIRAGANA, KATAKANA, THAI, LAO, KHMER, MYANMAR,
        LATIN, HANGUL, DEVANAGARI, ARABIC, CYRILLIC, OTHER;

        companion object {
            private val patterns by lazy {
                entries.dropLast(1).associateWith {
                    val name = it.name.lowercase().replaceFirstChar { c -> c.uppercase() }
                    Regex("\\p{Script=$name}")
                }
            }
            // Flow tests UTF-16 chars. Cache only BMP code points.
            private val scripts = arrayOfNulls<UnicodeScript>(65536)

            fun of(code: Int): UnicodeScript {
                val c = code.toChar()
                if (code < 128) return if (c.isLetter()) LATIN else OTHER
                scripts[code]?.let { return it }
                val text = c.toString()
                val script = patterns.entries.firstOrNull { it.value.matches(text) }?.key ?: OTHER
                scripts[code] = script
                return script
            }
        }
    }
}

internal fun <K, V : Any> MutableMap<K, V>.merge(key: K, value: V, combine: (V, V) -> V) {
    this[key] = this[key]?.let { combine(it, value) } ?: value
}

internal fun <K, V : Any> MutableMap<K, V>.putIfAbsent(key: K, value: V): V? {
    val previous = this[key]
    if (previous == null) this[key] = value
    return previous
}

internal fun <K, V : Any> Map<K, V>.getOrDefault(key: K, value: V): V = this[key] ?: value
internal fun <T> MutableCollection<T>.removeIf(predicate: (T) -> Boolean): Boolean = removeAll(predicate)
