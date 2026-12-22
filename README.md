<p align="center">
  <img src="Artwork/Flow-iOS.jpg" width="100%" alt="Flow for iOS — Your YouTube feed, ranked on your device. The Home screen in dark mode on iPhone.">
</p>

<p align="center">
  <strong><a href="#install-with-sidestore">Install with SideStore</a></strong> &nbsp; · &nbsp;
  <a href="https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa">Download IPA</a> &nbsp; · &nbsp;
  <a href="https://github.com/SimplyTyler/Flow-iOS/releases/latest">Latest release</a> &nbsp; · &nbsp;
  <a href="PORTING.md">Porting notes</a>
</p>

**Flow for iOS** lets you follow YouTube channels, build playlists and discover music on iPhone and iPad. Choose **For you** for recommendations based on what you watch and save, or **Latest** to see new uploads in chronological order.

[SimplyTyler](https://github.com/SimplyTyler) publishes this independent port of the [Flow Android Client](https://github.com/Flow-Tube/Flow) by A-EDev. Flow-Tube has not published or endorsed this build.

## Install with SideStore

<img align="right" src="Artwork/SideStore.png" width="150" alt="Scan to add the Flow source to SideStore">

You’ll need **iOS or iPadOS 16 or later** and [SideStore](https://docs.sidestore.io/docs/installation/install).

1. Scan the QR code from another screen, or open **Browse → Sources → +** in SideStore and paste the source URL below.
2. Confirm the source, then find **Flow** in **Browse** and tap **Free**. SideStore signs and installs the app.
3. For updates, refresh your sources in SideStore and check **My Apps**.

```text
https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/source.json
```

To **install manually**, save the [unsigned IPA](https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa) to Files. Open **My Apps → +** in SideStore and select `Flow.ipa`. The [latest release](https://github.com/SimplyTyler/Flow-iOS/releases/latest) also includes checksums and the complete source archive.

## What runs on iOS

On first launch you can choose interests, subscriptions and history settings or skip setup. Existing installations keep their library. The five tabs are **Home**, **Shorts**, **Music**, **Subs** and **Library**. Use the magnifier on Home or Music to search. The profile button switches between local libraries. App settings and personal media files are shared. Under **Settings**, try **Your taste**, **Interests & blocked topics** and **Deep Flow Mode**. Hold the Home logo to pause or resume learning.


| Feature | What you can do |
| --- | --- |
| Home | Choose interests, see learned topics, discover videos, resume playback and tune FlowNeuro with likes, impressions, Not interested and Too repetitive. |
| Music | Explore country charts, top artists, moods and genres. Use Speed dial, Shuffle play, artist search, Quick picks, Discover and Radio. MusicBrain uses your listening history for On repeat and Daily mix. |
| Shorts | Swipe vertically, tap a Short to play, save or share it, or hide Shorts in Settings. |
| Search and channels | Search YouTube, Shorts, live streams, songs and music videos in native results. Filter by upload date, duration, HD, captions or watch history. Paste a video link or follow a channel using its `UC` ID or `/channel/` URL. |
| Library | Save videos, manage a queue, make playlists and import Flow playlist or NewPipe subscription JSON. Watch Later merges into Saved. Imports skip channels without an ID. |
| Appearance | Pick from 26 palettes in light, dark or AMOLED mode. |
| Community tools | Turn on SponsorBlock to skip selected segments or DeArrow to show community titles and thumbnails. |

### Stream from YouTube

Open **Search**, enter a title or artist, then press **Search** on the keyboard. Select **YouTube Music** for **Songs** or **Music videos**. Tap a result to open it in Flow. By default Flow checks for a personal copy and then an exact match in Publisher streams. Otherwise the visible YouTube player requests playback once the watch screen is in view. YouTube can still ask you to tap Play or sign in. If a linked copy fails, choose **Play on YouTube** to try the embedded player without removing your copy. No API key, file import or account setup is needed to browse public results.

**Up next** puts your queue first, followed by search results and related videos. Turn on **Autoplay** there to continue automatically. If YouTube asks you to sign in or restricts the embed, tap **View watch page here** to use YouTube in a Safari window inside Flow, or **Open in YouTube**. Flow has no access to that Safari session. Signing in there does not sign in the embedded player. If the public catalog is unavailable, choose **Open web results**.

### Publisher streams

**Library → Downloads & files → Publisher streams** lists three open films from the [Blender Foundation](https://video.blender.org/) and seven tracks from [Kevin MacLeod](https://incompetech.com/). Tap a title to play its publisher-hosted edition through AVPlayer. The source page and license are shown with each title. The editions can differ from the YouTube uploads. For Blender films, Flow tries the publisher’s 480p and then 360p editions if the 720p stream fails.

In YouTube and Music search, look for **Native stream** or **Offline**. A matching video ID opens the supported source when you tap it. Other uploads with similar titles are separate items. To disable automatic publisher matches, turn off **Use publisher streams** in **Player & playback**.

When a public description contains a supported HTTPS media link, **Play natively from the description** shows the destination on the watch screen. Check the host and file before you confirm **Attach and play**. The link may point to a different recording. Flow remembers your selection and prefers the linked file on subsequent plays by default. The external host receives the playback request.

### Native playback and downloads

**Native playback needs a file or a direct media URL.** YouTube search results normally supply a watch link. Flow keeps YouTube's player available for those videos by default. You can turn off **Settings → Player & playback → Use YouTube’s embedded player**. Videos without another source then show **Open in YouTube** and **Attach my copy**. Background playback and offline storage in Flow require a separate source you have permission to use. For a live HLS stream with a seekable window, use **Go live** to catch up. Open **Playback information** to choose an available quality limit.

- **Stream a link** by pasting a direct HTTPS media URL in Search and choosing **Add and play**. You can import files or add links in **Library → Downloads** as well.
- **Connect a source to a video** from its watch screen. Use **Personal copy → Attach my copy** to select a file, enter a URL or reuse an existing download. When a description includes a supported direct link, look under **Media sources** and check its destination before attaching it. An external link can be a different recording. You can [export your own upload](https://support.google.com/youtube/answer/56100) and attach that file.
- **Save for offline use** by tapping the download arrow while playing a direct source. A checkmark means Flow validated the download. Find saved copies under **Offline** or view and cancel transfers under **Downloading**.
- **Listen in the background** by swiping the watch sheet down or leaving Flow. The native player keeps your queue, supports lock screen controls, and honors **Background audio** in **Player & playback**. The next queued item plays automatically when a native copy is available. With **Autoplay** on, an open, visible watch screen can switch from your copy to the next queued YouTube video. If Flow is minimized, in the background or the embedded player is disabled, playback stops at that item. **Autoplay** also allows the next suggested item if a native source is available.

Flow prefers an attached offline copy, then an attached stream. If you keep embeds on, you can change this behavior with **Prefer my media copies**. Detaching a source keeps the original in your media library. Media is shared across local profiles. History and resume positions belong to the selected profile.

<details>
<summary>Supported formats and storage</summary>

Flow supports MP4, M4V, MOV, M4A, MP3, WAV, AAC, AIF, AIFF, CAF and FLAC, subject to device codec support. Direct links need a supported file extension. HLS playlists (`.m3u8`) can stream live or on demand. Eligible, unprotected on-demand HLS streams can also be saved. Live broadcasts cannot be saved.

Downloads may use cellular data. Flow checks free space before saving and keeps a separate local copy of imported files. Its media folder is excluded from device backups. Removing the app deletes its copies.

</details>

## Privacy

Your history, playlists, preferences and media links, including query parameters, stay on your device. You can pause or clear history and disable personalized ranking in Settings. Opening or downloading a link contacts its host. Flow does not upload your files or run an analytics backend.

Search, selected artists, discovery topics, thumbnails, subscription feeds, public comments and embedded playback contact YouTube and Google. Your history and recommendation profile are stored locally. Exporting a library backup saves a copy of your subscriptions, playlists and saved items wherever you choose. Suggestions send partial searches as you type. In **Settings → History & privacy**, you can turn off suggestions, pause search history or clear past searches. Their [terms](https://www.youtube.com/t/terms) and [privacy policy](https://policies.google.com/privacy) apply.

SponsorBlock and DeArrow are off by default. SponsorBlock sends the first four characters of a hash of the playing video’s ID to `sponsor.ajay.app`. DeArrow sends video IDs for visible items to its branding and thumbnail services.

## How the port works

The build uses Kotlin source directly from [Flow-Tube/Flow at `e3c0725`](https://github.com/Flow-Tube/Flow/tree/e3c0725cd3d94a1a1cb802499f0de82ebeb81596) in `Vendor/Flow`. It uses no third-party iOS port or prebuilt IPA.

Kotlin/JS compiles the selected algorithms and [iOS adapters](Port) into a module that runs locally in JavaScriptCore. SwiftUI renders the feeds, catalog results and watch screen. Swift requests public metadata from YouTube and YouTube Music using undocumented interfaces that may change. WebKit hosts the YouTube player and optional web search. AVPlayer handles your own media.

The iOS app uses read-only guest comments. It lacks Android’s Media3 pipeline, full recommendation graph, casting, device sync and account features. The iOS feed uses fewer recommendation inputs than Android. The [porting notes](PORTING.md) list the original Kotlin files and explain the differences.

## Build from source

Use a Mac with Xcode 16+, Python 3.10+, JDK 21, Node.js 18+ and Git. Clone with submodules as shown below, or download [Flow-source.zip](https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow-source.zip) and start at the first Python command in the extracted project. GitHub’s automatic source archives omit the Android submodule.

```sh
git clone --recurse-submodules https://github.com/SimplyTyler/Flow-iOS.git
cd Flow-iOS
python3 scripts/port.py
python3 -B -m unittest discover -s Tests -p 'test_*.py'
open Flow.xcodeproj
```

The port script verifies the Kotlin compiler download, prepares the Android files in a temporary directory, runs the module tests and generates `Flow/AndroidFlow.txt`. Run it again after changing Kotlin inputs.

## Help and contributions

[Report a bug](https://github.com/SimplyTyler/Flow-iOS/issues/new?template=bug_report.yml) or [suggest a feature](https://github.com/SimplyTyler/Flow-iOS/issues/new?template=feature_request.yml). For help setting up SideStore, see its [troubleshooting guide](https://docs.sidestore.io/docs/troubleshooting/common-issues.html).

See [Contributing](.github/CONTRIBUTING.md) for tests, pull requests and release checks.

## License and credits

[Flow Android Client](https://github.com/Flow-Tube/Flow) © 2025–2026 Flow | A-EDev and contributors. This modified iOS distribution uses the original Flow artwork and is distributed under the [GNU General Public License v3](LICENSE). Original notices and third-party attributions are retained in the upstream checkout.
