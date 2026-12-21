# Flow for iOS

An independent, partial port of the [Flow Android Client](https://github.com/Flow-Tube/Flow) by A-EDev for iPhone and iPad running iOS 16 or later. This is a community build from SimplyTyler. Flow-Tube has not published or endorsed this release.

## Install with SideStore

In SideStore, open **Browse → Sources → +**, paste the source URL below and add the source. Find **Flow** in Browse and tap **Free**. SideStore signs the app on your device. If you're viewing this on another screen, scan the QR code with your iPhone to open the source.

```text
https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/source.json
```

<img src="Artwork/SideStore.png" alt="Add this source to SideStore" width="200">

Already installed from this source? Refresh sources and check for Flow updates in SideStore. For manual installation, download the [unsigned IPA](https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa) to Files and use **My Apps → +** in SideStore. See [SideStore documentation](https://docs.sidestore.io/) for initial setup.

## Native playback and downloads

1. Open **Library → Downloads & files → +**. Import an audio or video file from Files, or paste a direct HTTPS media link that you have permission to use.
2. Choose **Add link** to stream or **Add and download** to keep a local copy. The checkmark confirms Flow has validated the saved file. Use **Offline** to browse saved copies and **Downloading** to view or cancel transfers.
3. Play a file, minimize the player with the down arrow, or lock the screen. The mini player and system media controls share the same queue. **Settings → Native player** controls background audio and rewind after a pause.

Supported file types include MP4, M4V, MOV, M4A, MP3, WAV, AAC, AIFF, CAF and FLAC, subject to device codec support. Direct links need a supported file extension. HLS (.m3u8) streams online only. Downloading can use cellular data. Removing the app also removes its private media copies.

**YouTube watch links** use the visible YouTube embed. This player does not offer native stream URLs, background audio or downloads through Flow. For a video you own, [export your own upload](https://support.google.com/youtube/answer/56100), open its watch page in Flow and choose **Attach my copy**. Flow prefers the attached copy on future plays unless you disable that setting. The copy also appears under **Downloads & files**.

## What runs on iOS

The build checks out [Flow-Tube/Flow at e3c0725](https://github.com/Flow-Tube/Flow/tree/e3c0725cd3d94a1a1cb802499f0de82ebeb81596) under `Vendor/Flow`. The [port adapters](Port) compile selected Kotlin sources from that checkout into an offline JavaScriptCore module using Kotlin/JS. No third-party iOS port or prebuilt IPA is used.

The [porting notes](PORTING.md) list all 42 upstream Kotlin inputs, the changes needed for iOS and the differences from Android.

- **Home** ranks public uploads from followed channels and a starter selection with FlowNeuro. Explore Flow's topics, switch to Latest or resume a video.
- **Shorts** on Home uses Flow's channel ordering. Open a Short in portrait, move between clips or hide Shorts from feeds in Settings.
- **Music** uses MusicBrain for Quick picks, Discover, Radio, On repeat and Daily mix. New tracks come from a small starter catalog. History powers personalized mixes.
- **Search** filters your library, opens YouTube or YouTube Music search, and accepts YouTube video links. Follow a channel by its UC ID or channel link.
- **Library** supports saved videos, queue, history, playlists and single-file imports. Choose the import button in Library for Flow playlist JSON or NewPipe subscription JSON. Watch later imports merge into Saved. Channels without a UC ID are skipped.
- **Settings** offers Flow's 26 built-in palettes with light, dark and AMOLED variants. Optional SponsorBlock and DeArrow features use Flow's segment and branding logic.

SwiftUI replaces Jetpack Compose. WebKit hosts YouTube search and playback. Public channel feeds and oEmbed supply metadata. Videos that prohibit embedding may require opening YouTube. Android's Media3 pipeline, YouTube stream downloads, account sync, native comments, infinite Shorts discovery and full Android recommendation inputs remain outside this port.

## Privacy

Flow keeps media links, including any query parameters, on your device. Opening or downloading a link contacts its host. Importing a file makes a separate local copy. Flow checks free space before saving and excludes the media folder from device backups. It does not upload your files. The simulator test uses a silent synthetic recording from this repository.

History, preferences and playlists stay on the device. You can pause history, clear it or disable personalized ranking in Settings. Search, thumbnails, feeds and playback contact YouTube and Google. Their [terms](https://www.youtube.com/t/terms) and [privacy policy](https://policies.google.com/privacy) apply.

SponsorBlock and DeArrow are off by default. SponsorBlock sends a four-character prefix of the playing video's ID hash to sponsor.ajay.app. DeArrow sends video IDs for visible items to the branding and thumbnail services. The app has no analytics backend.

## Build from source

Use a Mac with Xcode 16 or later, Python 3.10+, JDK 21, Node.js 18+ and Git. Clone recursively or use the complete `Flow-source.zip` attached to a release. GitHub's automatic source archive omits submodules.

```sh
git clone --recurse-submodules https://github.com/SimplyTyler/Flow-iOS.git
cd Flow-iOS
python3 scripts/port.py
python3 -B -m unittest discover -s Tests -p 'test_*.py'
open Flow.xcodeproj
```

The port script downloads the pinned JetBrains Kotlin compiler, checks its SHA-256, prepares the Android files in a temporary directory, runs the module tests and generates `Flow/AndroidFlow.txt`. Run it again after changing Kotlin inputs. The [release workflow](.github/workflows/ios.yml) tests JavaScriptCore and the Swift library, builds an arm64 IPA and publishes the SideStore feed, icon, checksums and corresponding sources. Increase MARKETING_VERSION in both project configurations for a new release.

## License and credits

[Flow Android Client](https://github.com/Flow-Tube/Flow) © 2025–2026 Flow | A-EDev and contributors. This modified iOS distribution uses the original Flow artwork and is distributed under the [GNU General Public License v3](LICENSE). Original notices and third-party attributions are retained in the upstream checkout.
