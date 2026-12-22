<p align="center">
  <img src="Artwork/Flow-iOS.jpg" width="100%" alt="Flow for iOS on iPhone and iPad. The YouTube search and Music screens.">
</p>

<p align="center">
  <strong><a href="#install-with-sidestore">Install with SideStore</a></strong> &nbsp; · &nbsp;
  <a href="https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa">Download IPA</a> &nbsp; · &nbsp;
  <a href="https://github.com/SimplyTyler/Flow-iOS/releases/latest">Latest release</a> &nbsp; · &nbsp;
  <a href="#how-playback-works">Player guide</a>
</p>

**Flow for iOS** brings YouTube, Shorts, music and your own media together on iPhone and iPad. Follow channels, explore regional charts and build playlists. Flow uses the original FlowNeuro and MusicBrain algorithms to rank recommendations on your device.

> [!NOTE]
> **How close is the player to Flow on Android?**
>
> We’re getting close, but the players still look and behave differently. Playback has been one of the hardest parts to bring to iOS because Android’s Media3 player can’t run here. We’re doing our best to match the original Flow build, from the controls you see to how videos resume and the queue advances.
>
> Most YouTube videos use YouTube’s embedded player. **Background audio and offline downloads require a [supported native source](#how-playback-works).**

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

<p align="center">
  <img src="Artwork/Home.jpg" width="30%" alt="Home with New to you, Recently uploaded and Live filters">
  &nbsp;
  <img src="Artwork/Player.jpg" width="30%" alt="The native player showing Kevin MacLeod’s Meatball Parade from the publisher">
  &nbsp;
  <img src="Artwork/Library.jpg" width="30%" alt="Library with Flow Recap, Watch Later, playlists and downloads">
  <br>
  <sub>Home, the native player and Library in the <a href="https://github.com/SimplyTyler/Flow-iOS/actions/runs/51160141499">Flow 0.7.1 iPhone simulator run</a></sub>
</p>

Pick interests, channels and favorite artists during setup, or skip ahead and choose them later. Tap the magnifier to search YouTube or YouTube Music. You can browse public results without an API key or a YouTube account.

| Tab | What you can do |
| --- | --- |
| **Home** | Switch from **All** to **New to you**, **Recently uploaded** or **Live**. Tune your feed with likes, **Not interested** and **Too repetitive**. |
| **Shorts** | Swipe vertically, tap to play, save or share a clip. Hide Shorts in **Settings → Feeds & content**. |
| **Music** | Start with Speed dial, explore charts and artists, or pick a mood. MusicBrain builds On repeat and Daily mix from your listening history. |
| **Subs** | Catch up on channels you follow. To add one, open **Library → Subscriptions → Subscribe by link or channel ID** and use a `UC` ID or a `/channel/` URL. |
| **Library** | Revisit Watch Later, history, playlists, saved Shorts and your monthly Flow Recap. Find your files in **Local media** and saved streams in **Downloads**. |

<details>
<summary>Personalization, profiles and imports</summary>

- Open **Settings → Your taste** to see what Flow has learned. Use **Interests & blocked topics** to adjust it. Hold the Home logo to toggle **Deep Flow Mode**, which pauses learning and search history.
- Tap the profile button to switch local libraries. Watch history and resume positions follow the selected profile. App settings and media files are shared across profiles.
- Choose from 26 palettes with light, dark and AMOLED modes. Turn on SponsorBlock or DeArrow under **Settings → Integrations**.
- Import Flow playlist JSON or NewPipe subscription JSON. Flow merges imported Watch Later entries with your existing list and skips subscriptions without a channel ID. **Library → Backup & restore** exports and merges playlists, subscriptions and saved videos.

</details>

## How playback works

By default, Flow checks for an attached offline copy, then a personal stream, then an exact video ID match in its publisher catalog. If none is available, it opens YouTube’s embedded player. Look for the search result labels **Native stream** or **Offline**.

| What you open | What to expect |
| --- | --- |
| YouTube video, song or Short | The embedded player needs to stay visible. YouTube controls quality, ads, sign-in and whether the video can play inside Flow. |
| Publisher stream | Apple’s AVPlayer plays the publisher’s own edition. It may differ from the YouTube upload. |
| Your file or a supported HTTPS media link | Native controls, background audio and lock screen playback. Supported files and eligible on-demand HLS streams can be saved offline. Live streams are online only. |

### Stream from YouTube

Enter a title or artist and press **Search**. Filter videos by date, duration, HD, captions or watch history. For music, choose **YouTube Music → Songs** or **Music videos**. Tap a result to open it. If the catalog is unavailable, choose **Open web results**.

**Up next** puts your queue first, then search results and related videos. With **Autoplay** on, an open watch screen can move from a native track to a YouTube video. Background playback stops when it reaches an item that needs the visible YouTube player.

<details>
<summary>What if a video won’t play?</summary>

- YouTube may ask you to tap Play or sign in. Choose **Watch page** on the error screen, or **YouTube → View watch page here** to open Safari inside Flow. The embedded player has a separate sign-in session. You can also choose **Open in YouTube**.
- If an attached copy fails, choose **Play on YouTube** to try the embedded player without removing the copy.
- Under **Settings → Player & playback**, you can change **Prefer my media copies**, **Use publisher streams** and **Use YouTube’s embedded player**. With embeds off, videos without another source offer **Attach my copy** or **Open in YouTube**.

</details>

### Publisher streams

Try the native player without importing a file. Open **Library → Downloads → Manage all files and links → Publisher streams** and tap a title, such as *Sintel* or *Meatball Parade*.

The [catalog](Flow/Core/PublisherMedia.swift) includes three [Blender Foundation](https://video.blender.org/) films and seven [Kevin MacLeod](https://incompetech.com/) tracks, each with a source and license. Flow matches exact video IDs. If a Blender film fails at 720p, [version 0.7.1](https://github.com/SimplyTyler/Flow-iOS/releases/tag/v0.7.1) tries 480p and then 360p while keeping your place in the same film.

### Native playback and downloads

- **Import a file** under **Library → Local media → Import from Files**. For a direct HTTPS media link, paste it in Search and tap **Add and play**, or use **Library → Downloads → Add media link**.
- **Attach your own copy** from **Personal copy** or **Media sources** on the watch screen. Tap **Attach my copy** to select a file, link or download. You can [export your own upload](https://support.google.com/youtube/answer/56100) and attach it. Detaching a copy keeps it in your library.
- **Use a link from a description** when Flow offers **Play natively from the description**. Check the host and recording before choosing **Attach and play**. The link may lead to a different recording. Only use sources you have permission to play or save.
- **Save a supported stream** using the download arrow. A checkmark confirms that Flow validated the copy. Under **Manage all files and links**, use **Offline** for saved items and **Downloading** to view or cancel transfers.
- **Keep listening** by enabling **Background audio** in **Settings → Player & playback**. Swipe down to minimize the native player. Open **Playback information** to set an available quality limit, or use **Go live** on a live stream with a seekable window.

<details>
<summary>Supported formats and storage</summary>

Flow supports MP4, M4V, MOV, M4A, MP3, WAV, AAC, AIF, AIFF, CAF and FLAC, subject to device codec support. Direct links need a supported file extension. HLS playlists (`.m3u8`) can stream live or on demand. Eligible, unprotected on-demand HLS streams can also be saved. Live broadcasts cannot be saved.

Downloads may use cellular data. Flow checks free space before saving and keeps a separate local copy of imported files. Its media folder is excluded from device backups. Removing the app deletes its copies.

</details>

## Privacy

Flow stores your history, playlists, preferences and media links locally, including any query parameters. Opening or downloading a link contacts its host. An exported backup goes wherever you save it. Flow does not upload your media files or run an analytics backend.

Search, suggestions, selected artists, discovery topics, thumbnails, subscriptions, public comments and embedded playback contact YouTube and Google. Their [terms](https://www.youtube.com/t/terms) and [privacy policy](https://policies.google.com/privacy) apply. Suggestions send partial searches as you type. Turn them off or manage search and watch history in **Settings → History & privacy**.

SponsorBlock and DeArrow are off by default. For embedded playback, SponsorBlock sends the first four characters of a hash of the video ID to `sponsor.ajay.app`. DeArrow sends visible video IDs to its branding and thumbnail services.

## How the port works

The build uses Kotlin source directly from [Flow-Tube/Flow at `e3c0725`](https://github.com/Flow-Tube/Flow/tree/e3c0725cd3d94a1a1cb802499f0de82ebeb81596) in `Vendor/Flow`. It uses no third-party iOS port or prebuilt IPA. Kotlin/JS compiles the selected algorithms and [iOS adapters](Port) into a module that runs locally in JavaScriptCore.

SwiftUI draws the feeds, search results and watch screen. WebKit hosts the YouTube player and optional web search. AVPlayer handles publisher streams and personal media. Public catalog requests use undocumented interfaces that may change.

Comments are read-only. Account features, casting, device sync and the full Android recommendation graph are still missing. See the [porting notes](PORTING.md) for the shared code and the [playback differences](PORTING.md#playback-and-offline-storage).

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
