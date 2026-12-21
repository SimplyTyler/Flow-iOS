// SPDX-License-Identifier: GPL-3.0-only
// iOS bridge for the Flow Android Client, https://github.com/Flow-Tube/Flow
import io.github.aedev.flow.data.local.*
import io.github.aedev.flow.data.local.Duration
import io.github.aedev.flow.data.paging.toSearchParams
import io.github.aedev.flow.ui.components.search.recentOrMatching
import io.github.aedev.flow.ui.components.search.shownHistory
import io.github.aedev.flow.ui.components.search.withoutShownHistory
import io.github.aedev.flow.ui.screens.settings.index.SearchableSetting
import io.github.aedev.flow.ui.screens.settings.index.SettingsSearch
import io.github.aedev.flow.utils.filterBySearch

private fun strings(value: dynamic): List<String> =
    if (value == null) emptyList() else value.unsafeCast<Array<String>>().asList()

private fun token(data: dynamic): String? = SearchFilter(
    contentType = ContentType.valueOf(data.content as? String ?: "ALL"),
    duration = Duration.valueOf(data.duration as? String ?: "ANY"),
    uploadDate = UploadDate.valueOf(data.date as? String ?: "ANY"),
    sortType = SortType.valueOf(data.sort as? String ?: "RELEVANCE"),
    features = strings(data.features).mapTo(mutableSetOf()) { SearchFeature.valueOf(it) },
).toSearchParams(exactQuery = data.exact == true)

@JsExport
fun flowSearch(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val query = (data.query as? String)?.trim().orEmpty()
    val history = strings(data.history).map { SearchHistoryItem(query = it) }
    return when (data.action as String) {
        "params" -> JSON.stringify(token(data))
        "record" -> {
            val updated = if (query.isBlank()) history else history.withSearch(
                query = query, type = SearchType.TEXT, filters = null,
                maxSize = DEFAULT_MAX_HISTORY_SIZE, now = 0L
            )
            JSON.stringify(updated.map { it.query }.toTypedArray())
        }
        "recent" -> JSON.stringify(
            history.recentOrMatching(query).shownHistory(data.showAll == true).map { it.query }.toTypedArray()
        )
        "suggestions" -> JSON.stringify(strings(data.items).withoutShownHistory(history) { it }.toTypedArray())
        "settings" -> {
            val entries = data.entries.unsafeCast<Array<dynamic>>().map { row ->
                SearchableSetting(
                    entry = row.id as String,
                    title = row.title as String,
                    summary = row.summary as? String,
                    keywords = strings(row.keywords),
                    breadcrumb = row.group as String,
                )
            }
            JSON.stringify(SettingsSearch.search(query, entries).map { it.entry }.toTypedArray())
        }
        "local" -> {
            val items = strings(data.items)
            JSON.stringify(items.indices.toList().filterBySearch(query) { items[it] }.toTypedArray())
        }
        else -> "null"
    }
}
