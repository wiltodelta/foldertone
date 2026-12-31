# Build and test Foldertone

Open `Foldertone.xcodeproj` in Xcode, choose scheme `Foldertone` and an iPhone simulator, then run. The deployment target is iOS 17.0. The app has no external dependencies or environment variables.

The project uses automatic signing with development team `K2GT9Q4S6U` for the app and test targets. An iPhone build requires an Apple Development signing identity and a matching provisioning profile for the selected device. Sign in to this team in Xcode Settings > Apple Accounts, connect the iPhone, and select it as the run destination so Xcode can manage the profile. Signing is not required for a simulator build.

## Verify

```sh
scripts/check-ui.sh
```

The runner creates a unique device from an installed iOS runtime, runs without opening Simulator.app, and deletes only its own device afterward. Use `--dry-run` to inspect the selection, `--only-testing FoldertoneUITests/FoldertoneUITests/testEmptyLibraryAndMusicPicker` for a focused UI check, and `--out PATH` to retain logs and the result bundle in a chosen folder. `IOS_UI_RUNNER` overrides the shared runner path. `FoldertoneTests` covers recursive synchronization, source failures, legacy migration, cache safety, folder playlists, single-file routing, codec metadata, legacy tag encodings, event delivery, shuffle, repeat, and queue reconciliation. Run `scripts/check-engine.sh` for isolated macOS engine checks using the same shared scenarios. An optional scenario name limits the check, for example `scripts/check-engine.sh formats`. It creates and removes its own temporary workspace and never uses a personal music folder. The UI tests cover the system picker and playback flows. See [verification status](verification.md) for completed and blocked checks.

`scripts/check-ui.sh` runs on iPhone 17; add `--device-type com.apple.CoreSimulator.SimDeviceType.iPhone-Duo` for iPhone Duo, which on Xcode 27.2 needs its own runtime (`xcodebuild -downloadPlatform iOS -buildVersion 24B91016s`). The Duo moves navigation-bar items out of the navigation bar, so UI tests find bar buttons by identifier.

[GitHub Actions](../.github/workflows/build.yml) runs the non-UI checks on every push and pull request; the UI suite stays local because it drives the system Files picker. [A scheduled workflow](../.github/workflows/publish-release.yml) publishes the GitHub release once the App Store sells the tagged version. Check formatting locally with `xcrun swift-format lint --strict --recursive Foldertone FoldertoneTests FoldertoneUITests scripts`.

UI tests launch with the Debug-only `--isolated-storage` argument, which keeps sources, the index, local copies and the selected playlist in separate test storage, so the suite can run on your own iPhone without touching its library.

For a populated simulator preview, add `--sample-library` to the scheme's launch arguments. This Debug-only option creates synthetic tones without personal music or an iCloud account.

## Screenshots

Run `scripts/capture-screenshots.sh` with Python 3 and ffmpeg on the PATH.
It creates four albums with original covers and synthetic audio, adds a song
to one album during playback, and opens a separate folder of codec samples.
`scripts/draw-store-images.py` turns the result into the App Store frames and
the GitHub social preview.
The script captures the app on a temporary simulator and deletes it afterward.

To capture only the library, player and album in both appearances, pass a
folder of synthetic music as the first argument. Its name becomes the playlist
name.

## App icon

The icon follows the other apps’ visual style: a violet vertical gradient, a white glass folder, and a purple sound wave printed on it. Folderframe, the video sibling, uses the same folder with a strip of film. `scripts/draw-icon.py` generates the closed SVG layers and `Foldertone/AppIcon.icon` document. Regenerate with `python3 scripts/draw-icon.py`; edit the generator rather than its output. Xcode compiles the layered icon and fallback images for the existing deployment target.

## Device behavior

File presenters are unregistered when the app enters the background, as required by iOS. Reopening the app reconciles changes made while it was suspended. Background audio operates separately from source monitoring. File-provider notification delivery, security-scoped bookmark persistence, iCloud downloads, lock screen commands, and accessory playback need verification on an iPhone.

Apple references: [file presenters](https://developer.apple.com/documentation/foundation/nsfilepresenter), [iOS presenter lifecycle](https://developer.apple.com/documentation/foundation/nsfilecoordinator), [directory access](https://developer.apple.com/documentation/uikit/providing-access-to-directories), [media metadata](https://developer.apple.com/documentation/avfoundation/retrieving-media-metadata), and [background playback](https://developer.apple.com/documentation/avfoundation/configuring-your-app-for-media-playback).

## Release

`scripts/release.sh` archives, uploads and prepares a tagged release through the App Store Connect API; see the [App Store release procedure](release.md) and the [privacy policy](privacy.md).
