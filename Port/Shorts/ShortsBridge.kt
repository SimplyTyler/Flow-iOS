@file:OptIn(ExperimentalJsExport::class)

import io.github.aedev.flow.data.shorts.openingOnSeed
import io.github.aedev.flow.data.shorts.spreadChannels

private class ShortItem(val id: String, val channel: String)

@JsExport
fun flowShorts(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val items = data.items.unsafeCast<Array<dynamic>>().map { item ->
        ShortItem(item.id as String, item.channelID as? String ?: "")
    }
    val ordered = spreadChannels(items, ShortItem::channel)
    val seed = data.seed as? String
    val feed = if (seed == null) ordered else openingOnSeed(ordered, ShortItem(seed, ""), ShortItem::id)
    return JSON.stringify(feed.map(ShortItem::id).toTypedArray())
}
