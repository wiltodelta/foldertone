Act as a principal iOS engineer building Foldertone, a music player for files and folders selected through iOS Files.

## Project scope

- Read `README.md` for the product goal and initial scope.
- Open `Foldertone.xcodeproj`, scheme `Foldertone`. The deployment target is iOS 17.0; there are no external dependencies.
- `FolderImporter` persists per-source synchronization snapshots and coordinates read-only access. `MusicLibrary` owns observable library state; `MusicPlayer` owns AVPlayer and remote commands. `CoverFinder` is the only code that uses the network; tests and isolated launches never do. `MusicCatalog` builds albums and artists from the tracks; `CoverTint` picks cover colors by luminance, so check contrast there rather than per screen.
- Follow `docs/product.md` for folder playlists, single-file playback, metadata, and queue behavior.
- Follow `~/Documents/GitHub/claude-config/docs/ios-apps.md` for the shared native iOS appearance and accessibility conventions.
- Release with `scripts/release.sh` through the App Store Connect API key; the key's `.p8` stays in `~/.appstoreconnect/private_keys/` and its IDs in the ignored `.env`, never in the public repository.
- Never publish a GitHub release by hand: the scheduled `publish-release.yml` workflow publishes it from the tag once the App Store sells that version, and the website deploys its screenshots and README section by itself on its next scheduled refresh.
- zsh starts background jobs at nice 5, which starves the archive on a busy Mac: run `setopt nobgnice` before `scripts/release.sh &`.
- Follow `docs/release.md` for App Store releases; keep `Foldertone/PrivacyInfo.xcprivacy` and `docs/privacy.md` true to the code.
- The App Store page of every locale lives in `metadata/`; each release translates its What's New into `metadata/whats-new.json` for that version, or `scripts/asc.py` refuses it.
- Every user-visible string ships translated into each language in `knownRegions`, in `Foldertone/Localizable.xcstrings`; text built outside SwiftUI views uses `String(localized:)`. Compare the catalog with the keys `xcodebuild -exportLocalizations` extracts.
- A new source file needs a file reference, build file, group entry and sources-phase entry in `Foldertone.xcodeproj/project.pbxproj`, and a line in `scripts/check-engine.sh` when the shared scenarios compile it.
- The pre-commit gate is `./maintain.sh` (`xcrun swift-format lint --strict`, `scripts/check-engine.sh`, release-script tests, and `FoldertoneTests`); use `./maintain.sh --release` (or `GATE_RELEASE=1`) to add the generic iOS Release build.
- Use the checks in `docs/development.md`; `scripts/check-engine.sh` runs shared scenarios in an isolated temporary home. Sample playback hooks are Debug-only; codec fixtures are synthetic.
- UI tests launch the app only through their `launch` helper, which adds `--isolated-storage`, so a run on the owner's iPhone never touches the real library.
- UI tests find navigation-bar buttons by identifier (the system Back button is `BackButton`), never inside `navigationBars`: iPhone Duo moves bar items out of the navigation bar.
- `scripts/check-ui.sh` boots a fresh simulator every run, and first-boot migration can exceed five minutes, so run even a focused check detached.
- Preserve the one-screen library and native multi-selection file and folder picker. Keep file presenters active only in the foreground; background audio is separate. Use events and foreground reconciliation rather than periodic polling.
- Validate file and folder permissions across Files providers, cloud downloads, and physical playback controls on an iPhone; simulator success does not prove these behaviors.
- `scripts/draw-icon.py` generates `Foldertone/AppIcon.icon`; change its geometry and appearance in the generator, never in the generated layers.

## Personal website

The personal website (`wiltodelta/wiltodelta-app`, page `/projects/foldertone/`, plus the `privacy/` and `support/` pages the app links to) shows a library screenshot in both appearances, taken from `screenshots/library.png` and `library-dark.png`. At every release, regenerate them with `scripts/capture-screenshots.sh` when the pictured UI changed, then the App Store frames with `scripts/draw-store-images.py`, never rename or remove them without updating that repository in the same change, and follow its `docs/product-updates.md`, "What product repositories owe the site".

Website copy highlights only the main use cases and benefits; follow the site's `docs/product-updates.md`, "Visitor copy selection".
