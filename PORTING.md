# What Flow for iOS shares with Android

This independent iOS port uses code and artwork from the **[Flow Android Client](https://github.com/Flow-Tube/Flow)**, © 2025–2026 Flow | A-EDev and contributors, under the [GNU GPL v3](LICENSE). The upstream source is pinned to [commit `e3c0725`](https://github.com/Flow-Tube/Flow/tree/e3c0725cd3d94a1a1cb802499f0de82ebeb81596) in [`Vendor/Flow`](.gitmodules). SimplyTyler publishes the iOS build and SideStore feed independently of Flow-Tube.

**The app runs Flow's Kotlin algorithms on iOS.** Swift supplies the screens, YouTube feeds, web player and local library. For example, Swift fetches recent uploads, passes them to FlowNeuro and displays the ordered video IDs that Kotlin returns. The pool of available videos can therefore differ from Android even when both apps use the same scoring function.

## Which files come from Flow?

The build reads **51 Kotlin files** from the pinned repository. It compiles **27 unchanged** and adapts or extracts parts of **24**. Some files contribute a single type and others provide entire algorithms. Each module name links to the full upstream paths.

| Module | Unchanged Kotlin files | Adapted or excerpted Kotlin files |
| --- | --- | --- |
| [Neuro](Port/Neuro/sources.txt) | `NeuroCategories.kt`, `NeuroChunker.kt`, `NeuroEvidence.kt`, `NeuroFormats.kt`, `NeuroKeySpec.kt`, `NeuroPhrases.kt`, `NeuroScoring.kt`, `NeuroTopicCatalog.kt`, `NeuroVectorMath.kt` | `FlowNeuroEngine.kt`, `Models.kt`, `NeuroLanguages.kt`, `NeuroModels.kt`, `NeuroSpecificity.kt`, `NeuroText.kt`, `NeuroTokenizer.kt`, `RankTrace.kt` |
| [Music](Port/Music/sources.txt) | `MusicBrainLearn.kt`, `MusicBrainMixes.kt`, `MusicBrainRanker.kt` | `MusicBrainModels.kt` |
| [Player](Port/Player/sources.txt) | `SponsorBlockActionPolicy.kt`, `SponsorBlockCategories.kt`, `SponsorBlockSegmentResolver.kt` | `DeArrowBrandingPolicy.kt`, `DeArrowContent.kt`, `PlayerPreferences.kt`, `SponsorBlockSegment.kt` |
| [Theme](Port/Theme/sources.txt) | `FlowPalettes.kt` | `CustomTheme.kt`, `PaletteColors.kt`, `Theme.kt`, `ThemeCatalog.kt` |
| [Library](Port/Library/sources.txt) | None | `NewPipeSubscriptionCodec.kt`, `PlaylistFile.kt` |
| [Shorts](Port/Shorts/sources.txt) | `ShortsFeedOrdering.kt` | None |
| [Playback](Port/Playback/sources.txt) | `BackgroundPlaybackPolicy.kt`, `MusicResumePolicy.kt`, `PlaybackResumePolicy.kt`, `PlayerSeekPolicy.kt`, `ResumeRewindPolicy.kt`, `PlaylistQueueOrder.kt` | None |
| [Search](Port/Search/sources.txt) | `SearchFilter.kt`, `SearchHistoryEntries.kt`, `SearchFilterMapping.kt`, `SearchHistoryMatching.kt` | `SearchHistoryRepository.kt`, `SearchSuggestionPolicy.kt`, `YouTubeSearchParams.kt`, `ProtobufWriter.kt`, `SearchFolding.kt` |

## What changes on iOS?

### Search, Music and Up next

[Search](Port/Search) compiles Android's filter mapping and parameter encoding, recent search ordering, folding, matching and suggestion rules. Swift persists two local histories. [SearchScreen](Flow/Search/SearchScreen.swift) uses the ported functions to build a native list, retain each page and open selections in the watch screen.

[YouTubeCatalog](Flow/Core/YouTubeCatalog.swift) and [YouTubeResults](Flow/Core/YouTubeResults.swift) adapt the public metadata requests and parsing of [InnerTube.kt](https://github.com/Flow-Tube/Flow/blob/e3c0725cd3d94a1a1cb802499f0de82ebeb81596/app/src/main/java/io/github/aedev/flow/innertube/InnerTube.kt) and [SearchPageParser.kt](https://github.com/Flow-Tube/Flow/blob/e3c0725cd3d94a1a1cb802499f0de82ebeb81596/app/src/main/java/io/github/aedev/flow/innertube/pages/search/SearchPageParser.kt). [YouTubeMusicSearch](Flow/Core/YouTubeMusicSearch.swift) follows the song and video queries in [MusicSearchViewModel.kt](https://github.com/Flow-Tube/Flow/blob/e3c0725cd3d94a1a1cb802499f0de82ebeb81596/app/src/main/java/io/github/aedev/flow/ui/screens/music/MusicSearchViewModel.kt). These endpoints are undocumented and can change or limit requests. Results contain videos and tracks. Channel, artist, album and playlist pages are outside this search port.

The [watch screen](Flow/Player/WatchScreen.swift) uses the [YouTube IFrame API](https://developers.google.com/youtube/iframe_api_reference) for playback and requests related titles by video ID. The user queue takes priority over the current search and related picks. Auto-advance is off by default.


### Home and topics

[Neuro](Port/Neuro) keeps Flow's feature extraction, learning updates, channel and topic scoring, and diversity rules. It also brings over [40 language tables](Port/Neuro/resources.txt) and the catalog of 201 topics in 10 categories. JavaScriptCore handles Unicode normalization and word boundaries. The tokenizer uses Flow's normalized word forms in place of the JVM Snowball stemmer. Related spellings can score differently.

Each personalized ranking rebuilds its profile from up to 150 recent history entries and 50 saved videos. It excludes videos in the full local history and can omit near-duplicate titles or repeated channels. Choose **Latest** to see all loaded uploads in date order. [Discovery](Flow/Search/CatalogDiscovery.swift) adds rotating YouTube topics and the music showcase. Topic chips query YouTube and fall back to matching local titles and channel names.

Android's database, impression tracking, co-watch relationships and random score adjustments are omitted. Swift supplies fewer metadata fields than Android. For example, the feed adapter supplies no view counts or creator tags.

### Shorts

[Shorts](Port/Shorts) uses Android's `spreadChannels` to distribute a channel's Shorts across rounds of up to two per creator. A Kotlin/JS adapter supplies the JVM map operation. Swift recognizes Shorts from YouTube feed links and explicit Shorts URLs. The Shorts filter shows these uploads with previous and next controls in a portrait player. The Settings toggle hides Shorts from feeds. There is no infinite discovery service or native video preloading.

### Music

[Music](Port/Music) uses Flow's listening thresholds, artist preferences, ranking and mix selection. The model uses JavaScript dates and Kotlin maps in place of Java calendar and collection classes. [The iOS adapter](Port/Music/FlowMusic.kt) draws on the session and history logic in Android's `MusicBrainEngine.kt` and `MusicBrainBackfill.kt`. Those two files are references, outside the 51 compiled inputs.

Swift supplies tracks from the starter music feeds and identifies music history from the channel or how the track was opened. The adapter treats saves as favorite-artist signals. On repeat and Daily mix draw from the local history. A small library can leave either list empty.

### Playback and offline storage

[Playback](Port/Playback) supplies a Kotlin/JS equivalent of the Media3 time sentinel. The six original policy files govern background preference, resume and restart thresholds, seek bounds, optional rewind after a pause, shuffle and next-track decisions. Flow restarts songs under ten minutes and resumes longer tracks. The embedded player also uses the original resume thresholds for videos.

[NativePlayback](Flow/Native/NativePlayback.swift) uses AVPlayer, AVAudioSession and iOS media commands. Native playback applies to imported files and direct media links supplied by the user. [MediaStore](Flow/Native/MediaStore.swift) uses URLSession background transfers, private staging files, AVFoundation validation and a local catalog. The design follows Android's DownloadSpace, DownloadStaging, DownloadValidator and LocalCopySource. These Android platform classes are references. Swift keeps a 50 MiB reserve and checks the response length and playable tracks before marking a download complete. It accepts silent video. HLS is streaming only.

The Android YouTube stream resolver, Media3 playback service and segmented download pipeline do not run on iOS. The YouTube embed stays separate. See the [YouTube developer policies](https://developers.google.com/youtube/terms/developer-policies) for restrictions on offline storage and background playback.

### SponsorBlock and DeArrow

[Player](Port/Player) keeps Flow's category defaults, overlap handling, skip and mute decisions, and community title and thumbnail selection. The build extracts only the action enum from Android's player preferences, replaces serialization annotations and adapts thumbnail URL construction.

Both features are off by default. [Swift](Flow/Player/Community.swift) handles service requests. SponsorBlock receives a four-character hash prefix for the playing video. DeArrow requests include video IDs. The adapter ignores whole-video and point-of-interest segments. Swift applies decisions through the embedded player and displays community branding without rewriting the saved metadata.

### Appearance

[Theme](Port/Theme) uses Flow's 26 built-in palettes with light, dark and AMOLED variants. It reads names from Android's `app/src/main/res/values/strings.xml` and uses a small sRGB color type to run the palette calculations. [SwiftUI](Flow/Palette.swift) applies selected colors to native controls. Android wallpaper-based Material You and the custom theme editor are absent.

### Imports

[Library](Port/Library) keeps the import checks for Flow playlist and NewPipe subscription JSON, including version checks, YouTube ID validation and deduplication where applicable. Kotlin/JS readers replace JVM URL and JSON handling. [Swift](Flow/Playlists.swift) previews the import and merges accepted entries. Watch Later items go into Saved. Subscriptions need channel IDs, so handles and custom links are skipped. These imports cover UTF-8 JSON up to 16 MiB. Full Android backups and the Android export functions are outside this port.

## Which parts are native to iOS?

- [SwiftUI navigation](Flow/FlowApp.swift), [feeds](Flow/Feed.swift), [search](Flow/Search) and [library storage](Flow/Library.swift) use the [iOS data models](Flow/Core). The app keeps up to 200 distinct history entries in its local library.
- [WebKit](Flow/Player) hosts optional web results and the YouTube IFrame player. Playback remains subject to embedding restrictions, ads and sign-in requirements. [AVKit](Flow/Native) plays media provided separately by the user.
- [The release workflow](.github/workflows/ios.yml) builds the iPhone and iPad app. [The packaging script](scripts/package.py) creates the unsigned IPA and the SideStore update feed. SideStore handles signing and installation. See the [installation guide](README.md#install-with-sidestore).

## How to check the source

Use the release's `Flow-source.zip`, which [includes the pinned Android files](scripts/source_archive.py), or run `git submodule update --init` in a Git checkout. From the project root, run `python3 scripts/port.py` with Java and Node.js available.

[The build script](scripts/port.py) checks the Android revision or source archive manifest, copies the listed files into a temporary directory and runs each module's `prepare.py` on those copies. Kotlin/JS compiles the result with the iOS adapters and removes unused code. [Node tests](Tests/android.cjs) exercise the exported functions before the script writes `Flow/AndroidFlow.txt`.

[AndroidFlow.swift](Flow/AndroidFlow.swift) loads that bundled file in Apple's JavaScriptCore and passes data as JSON. The macOS workflow runs [bridge tests](Tests/BridgeTests.swift) and compares the packaged file to the generated one. These checks cover the code boundary. Playback and SideStore installation still need testing on an iPhone or iPad.
