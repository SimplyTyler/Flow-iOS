# Contributing to Flow for iOS

This repository covers the iPhone and iPad app, its Android code adapters and the SideStore feed. For the original Android client, see [Flow-Tube/Flow](https://github.com/Flow-Tube/Flow).

## Report a problem

Search [existing issues](https://github.com/SimplyTyler/Flow-iOS/issues) first. In a [bug report](https://github.com/SimplyTyler/Flow-iOS/issues/new?template=bug_report.yml), include the steps, expected result, Flow version, device and OS. For playback issues, tell us whether you opened an embedded YouTube video, a publisher stream, your own file or a direct media link. If you’re comparing the two apps, describe what the Android player did at the same step.

Issues are public. Remove account details, pairing files, private links and tokens from screenshots and logs. A [feature request](https://github.com/SimplyTyler/Flow-iOS/issues/new?template=feature_request.yml) is most useful when it describes what you want to do and where you get stuck.

## Work on the app

1. Follow the [build instructions](../README.md#build-from-source). If your checkout lacks the Android sources, run `git submodule update --init --recursive`.
2. Put iOS changes in [Flow](../Flow). For changes to shared logic, read the [porting notes](../PORTING.md) and edit the [adapters](../Port). The build applies them to temporary copies of the pinned Android files.
3. Run `python3 scripts/port.py` for Kotlin or adapter changes. It runs the [Node tests](../Tests/android.cjs) and regenerates the local JavaScriptCore bundle. Keep generated files and packaged builds out of the pull request.
4. For packaging or feed changes, run `python3 -B -m unittest discover -s Tests -p 'test_*.py'`. The [build workflow](workflows/ios.yml) lists the Mac commands for Swift, media and bridge tests.

## Open a pull request

Explain what changed and which checks you ran. For interface changes, include a screenshot if possible. For playback or installation changes, distinguish simulator results from tests on an iPhone or iPad. The [simulator check](workflows/simulator.yml) uses a silent test recording for native playback and offline relaunch. It does not test SideStore signing.

## Release notes for maintainers

For a new version, update `MARKETING_VERSION` in both [project configurations](../Flow.xcodeproj/project.pbxproj). The release workflow builds an unsigned arm64 IPA and publishes it with the SideStore feed, icon, checksums, license and source archive. Keep `main` at the build commit until publishing finishes. The workflow checks the branch before it creates a new tag.
