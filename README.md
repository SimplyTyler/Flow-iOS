# Flow for iOS

An independent, partial port of the [Flow Android Client](https://github.com/Flow-Tube/Flow) by A-EDev for iPhone and iPad running iOS 16 or later. This is a community build from SimplyTyler. Flow-Tube has not published or endorsed this release.

## Install with SideStore

In SideStore, open **Browse → Sources → +**, paste the source URL below and add the source. Find **Flow** in Browse and tap **Free**. SideStore signs the app on your device. If you're viewing this on another screen, scan the QR code with your iPhone to open the source.

```text
https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/source.json
```

<img src="Artwork/SideStore.png" alt="Add this source to SideStore" width="200">

The source and [unsigned IPA](https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa) become available when the first [release build](https://github.com/SimplyTyler/Flow-iOS/actions/workflows/ios.yml) passes. For manual installation, download the IPA to Files and use **My Apps → +** in SideStore. See [SideStore documentation](https://docs.sidestore.io/) for initial setup.

## What runs on iOS

The build checks out [Flow-Tube/Flow at e3c0725](https://github.com/Flow-Tube/Flow/tree/e3c0725cd3d94a1a1cb802499f0de82ebeb81596) under `Vendor/Flow`. The [port adapters](Port) compile selected Kotlin sources from that checkout into an offline JavaScriptCore module using Kotlin/JS. No third-party iOS port or prebuilt IPA is used.

The [porting notes](PORTING.md) list all 36 upstream Kotlin inputs, the changes needed for iOS and the differences from Android.

- **Home** ranks public uploads from followed channels and a starter selection with FlowNeuro. Explore Flow's topics, switch to Latest or resume a video.
- **Shorts** on Home uses Flow's channel ordering. Open a Short in portrait, move between clips or hide Shorts from feeds in Settings.
- **Music** uses MusicBrain for Quick picks, Discover, Radio, On repeat and Daily mix. New tracks come from a small starter catalog. History powers personalized mixes.
- **Search** filters your library, opens YouTube or YouTube Music search, and accepts YouTube video links. Follow a channel by its UC ID or channel link.
- **Library** supports saved videos, queue, history, playlists and single-file imports. Choose the import button in Library for Flow playlist JSON or NewPipe subscription JSON. Watch later imports merge into Saved. Channels without a UC ID are skipped.
- **Settings** offers Flow's 26 built-in palettes with light, dark and AMOLED variants. Optional SponsorBlock and DeArrow features use Flow's segment and branding logic.

SwiftUI replaces Jetpack Compose. WebKit hosts the YouTube embedded player and web search. Public channel feeds and oEmbed supply metadata. Videos that prohibit embedding may require opening YouTube. This version lacks the Android media pipeline, downloads, background audio, account sync, native comments, infinite Shorts discovery and full Android recommendation inputs.

## Privacy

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
