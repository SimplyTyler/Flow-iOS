# Flow for iOS

A SwiftUI video library for iPhone and iPad, inspired by [Flow for Android](https://github.com/Flow-Tube/Flow). This independent project was written from scratch. It is unaffiliated with Flow-Tube, YouTube and Google. No third-party app binaries or SDKs are included.

## Install with SideStore

If SideStore is already set up, scan this code with your iPhone or iPad to add the source.

![Add Flow to SideStore](Artwork/SideStore.png)

To add it manually, follow these steps.

1. On an iPhone or iPad running iOS 16 or newer, finish [SideStore setup](https://docs.sidestore.io/docs/installation/install).
2. Open **Sources** in SideStore and add the following URL. In versions with a Browse tab, open Sources from Browse.

   ```text
   https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/source.json
   ```

3. Select **Flow** from the source and install. SideStore signs the app on your device. Keep the source to receive new builds. Certificate refreshes are separate from version updates.

For a manual install, download [Flow.ipa](https://github.com/SimplyTyler/Flow-iOS/releases/latest/download/Flow.ipa) in Safari. In SideStore open **My Apps → +**, then choose the file. The [release page](https://github.com/SimplyTyler/Flow-iOS/releases/latest) includes SHA-256 checksums.

## First preview

- **Home** displays new uploads from eight starter channels and your follows. The Music tab on Home draws from KEXP, Lofi Girl and Trap Nation. Pull down to refresh.
- **Search** filters your library and loaded feeds as you type. Submit a query to open YouTube or YouTube Music search. Tap a result or paste a video, Shorts or music link directly. YouTube may require consent or limit web playback. If a link won't play embedded, open it in YouTube.
- **Following** lists channel uploads by date. Follow from a video menu or add a channel ID starting with `UC`. A channel's `@handle` alone does not supply a feed ID.
- **Library** keeps saved links, a reorderable queue and up to 200 watched videos. Playback starts with a tap. After a video ends, choose **Continue queue** to open the next item.
- **Settings** lets you pause history, clear watch progress, turn off personalized sorting and choose a light or dark appearance.

This preview uses YouTube’s [official embedded player](https://developers.google.com/youtube/iframe_api_reference). Ads, sign-in prompts and embedding restrictions can apply. It does not implement offline downloads, background audio, ad blocking, SponsorBlock or Android's FlowNeuro engine.

## Data use

Flow ranks new uploads locally using the titles and channels of watched and saved videos, recency and channel diversity. Disabling personalization switches Home to chronological order. The library is stored in the app's Application Support directory and excluded from backup. Deleting the app removes that file. Flow has no analytics service.

Feeds, titles, artwork, searches and playback still make network requests to YouTube and Google, which can receive your IP address, queries and the channels or videos requested. The embedded search and player use temporary WebKit storage. External browsers and the YouTube app have their own history and account settings. See the [YouTube Terms of Service](https://www.youtube.com/t/terms) and [Google Privacy Policy](https://policies.google.com/privacy).

## Build

Open `Flow.xcodeproj` in Xcode 16 or newer. The Flow scheme has no external packages. For a local device build on macOS, run these commands from the repository root.

```sh
mkdir -p build
xcrun swiftc -swift-version 5 Flow/Core/*.swift Tests/CoreTests.swift -o build/CoreTests
build/CoreTests
python3 -B -m unittest discover -s Tests -p 'test_*.py'
xcodebuild -project Flow.xcodeproj -scheme Flow -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/build/DerivedData" \
  CONFIGURATION_BUILD_DIR="$PWD/build" CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
python3 scripts/package.py build/Flow.app dist --repo SimplyTyler/Flow-iOS
```

The [GitHub Actions workflow](.github/workflows/ios.yml) tests and builds on macOS when the app, project, scripts, tests or workflow change on main. It publishes an unsigned IPA, source JSON, icon and checksums for each new marketing version. Increment `MARKETING_VERSION` in both project configurations to publish an update. Keep the bundle ID stable so SideStore recognizes the app.

## Device checks

Verify first launch, a video link and a search result, embedding failure and the YouTube fallback, saving, queue reordering and resume after relaunch, history off, and following a channel. Run these checks on the target device before relying on a preview.
