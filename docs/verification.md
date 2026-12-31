# Verification

## Completed checks

The app and test bundles build for the iOS simulator. A signing-disabled Release device build also passes; this does not mean the app has been signed or installed on a physical iPhone.

The XCTest suite passes on a clean iPhone 17e simulator. The shared engine scenarios also pass through `scripts/check-engine.sh` in an isolated macOS home. Coverage includes:

- Recursive additions, removals, renames, moves into nested folders, replacement audio, and hidden subfolders.
- Independent source snapshots, offline roots, reconnecting sources, incomplete traversal, and unreadable existing files.
- Original bookmark and index migration, overlapping selections, persistent flat folder playlists, and single-file playback routing.
- Event-driven updates through actual coordinated filesystem writes, presenter registration and removal, foreground reconciliation, and edits that preserve file size and modification date.
- MP3, FLAC, AAC, ALAC, WAV, and AIFF decoding readiness, with embedded title, artist, album, and artwork in tagged formats.
- FLAC PICTURE decoding and rejection of truncated metadata.
- Shuffle without unintended repeats, repeat modes, queue reconciliation, and safe cleanup of unused local copies.
- Player metadata updates after a rename and clearing playback after removal.

The UI suite passes the system picker, playlist selection, search, real synthetic-file playback, pause, next track, shuffle, repeat, Play all keeping the player's shuffle mode, Up next, library restoration, and automatic single-file playback without a folder playlist. Screens were captured from the shipping iOS renderer and inspected in light and dark appearances. Maximum accessibility text size was also exercised; the single Play all button keeps its label on one line and playback controls stay anchored below scrolling content.

Temporary negative variants confirmed the scenarios detect disabled notifications, append-only retention, broken rename identity, erased offline snapshots, skipped subfolders, incomplete traversal treated as deletion, file-created playlists, lost single-file routing, missed cache cleanup, missing FLAC tags and covers, lost legacy identities, broken shuffle/repeat, incorrect persistence, incorrect cover dimensions, and ignored malformed metadata. A preserved-date overwrite failed before the notification invalidation fix and passed after it.

Test definitions are the source of truth: `FoldertoneTests/FoldertoneTests.swift` and `FoldertoneUITests/FoldertoneUITests.swift`. Regeneration of the synthetic codec samples is documented in `FoldertoneTests/Fixtures/README.md`.

## iPhone Duo

On 2026-12-13 the suite ran on an iPhone Duo simulator (Xcode 27.2, the Duo's own iOS 27.2 runtime) and on iPhone 17. The Duo cover screen moves the status bar and navigation-bar items into a column beside the content, outside the navigation bar in the accessibility tree, so the Close buttons of the player, Up next and Sources sheets now carry identifiers and the tests find them and the Back button by identifier. Library, player, Up next and Sources renders on the Duo were inspected; long names in Removed Songs truncate as on other iPhones. Both devices passed 15 unit tests and four UI tests with one skipped. Folding, unfolding and landscape on the Duo were not covered: XCUITest cannot pose that simulator. A physical iPhone Duo was not tested.

## Mini-player pause fix

A reported pause failure during playlist playback reproduced on an iOS 26.5 simulator with a 30-track folder: the mini-player's Pause button was hittable only on its 17 by 19 point glyph, and taps there or on the bar's padding reached the track row scrolled behind the bar, restarting a track instead of pausing. Temporary playback logging showed `play(row)` for those taps and `toggle` for the full player's button. The fix puts the 44-point frame inside each button label and gives the bar a content shape; the same probe then paused and resumed from the mini-player, and a padding tap no longer started a row. `testLibrarySearchAndPlayback` now pauses and resumes from the mini-player and fails against the previous layout.

## Folders and system search

On 2026-12-14 the library adopted Folderframe's folder list and the system's default search placement. The UI suite passed on iPhone 17 and iPhone Duo simulators running iOS 27.2, and `scripts/check-engine.sh` passed. It found that disconnecting a folder from its own screen left that screen open; the screen now closes. Keeping the mini-player visible during search, and confirming Disconnect without removing the folder, each made the suite fail. The Folders sheet, its confirmation and the library with the search field were inspected in the light appearance. Dark appearance and the largest text sizes of the Folders sheet, VoiceOver and a physical iPhone were not checked.

## Albums, artists and cover colors

On 2026-12-16 the library gained album and artist pages, the album shelf, search for both, and covers that color the player. The full suite passed on an iPhone 17 simulator running iOS 27.2, as did `scripts/check-engine.sh`, a signing-disabled Release device build and the comparison of exported localization keys with the catalog.

Library, albums, album, artist, search and player renders were inspected with 30 synthetic songs: in light and dark, at the largest accessibility text size, in landscape and with Increase Contrast on iPhone 17 (Increase Contrast without the album list and artist page), and partly on iPhone SE and the iPhone Duo cover screen. They found two faults, both fixed and rendered again: search results started below the keyboard, and on the Duo a cover sized by a share of the height pushed the timeline under the controls.

Ignoring disc numbers, merging compilations into one artist's album, keeping guests as separate artists, dropping album order in playlists, leaving old covers in the catalog, letting a bright detail outweigh the background, coloring gray covers and darkening the shades each made the engine scenarios fail.

CI on macOS 26 then failed the `formats` scenario: that system decodes the percent-encoded © of the iTunes year key to a replacement character, where version 27 returns nothing, so the year of M4A files was lost. Tag names are now compared undecoded, and the scenarios pass on both.

The Duo's inner display, VoiceOver and a physical iPhone were not checked.

## Third UI audit

On 2026-12-24 the app's screens were captured before and after the fixes on iPhone 17 and iPhone SE simulators running iOS 27.2 with synthetic music: light and dark, Increase Contrast, landscape, Arabic, the largest accessibility text size, and empty, syncing, unreadable and unplayable sources, plus lists emptied by removing songs. The iPhone Duo cover screen was captured in light appearance.

It found and fixed an empty or syncing All Music that read "No Results", Up Next that claimed to be finished while the playlist repeats, a tapped song that turned shuffle off, tracks of an hour or more timed in minutes, an unplayable song shown as loading for good, whose alert closed the player, rows off the page title, by 8 points or by 4 on phones at least 414 points wide, a landscape mini-player wider than the rows, player mode buttons of three sizes, previous and next in mirrored places in right-to-left languages, a mini-player that covered half of an iPhone SE at the largest text size, and a purple Disconnect swipe. Folders now says why its sources are disabled during a sync. At the largest text size it also fixed an album title cut to one line, a Restore button broken in the middle of its word, and the empty library's button cutting into its glyph. Notes under lists measured 3.29:1 in the system secondary color and now measure 8.85:1. An emptied Removed Songs list no longer turns white. Buttons, titles and menu items now share title-style capitalization.

`performAccessibilityAudit` with every check ran on each screen in light appearance on iPhone 17 and reported missing descriptions and small hit regions only in the system keyboard and search field; its other contrast reports with a named element measured at least 5.9:1 in the captures that were sampled. The string catalog holds exactly the keys that `xcodebuild -exportLocalizations` extracts, translated into every language.

Xcode 27.3 does not offer the iOS 17 or 18 simulator runtimes, so the fallbacks for iOS 17 to 25 were rendered on iOS 27.2 by switching the iOS 26 branches off in a copy of the project. That shows the app's own materials and buttons, not the older system bars around them. VoiceOver speech and gestures, the Duo's inner display and a physical iPhone were not checked in this pass.

## Code and documentation review

On 2026-12-29 a review reproduced and fixed four faults: the release script never noticed a Debug launch argument, because `grep -q` cut `strings` off and `pipefail` turned the match into a miss; a removed song chosen again in Files neither returned nor played; one MIDI or WMA file marked its whole folder as unavailable; and a cancelled sync kept saying it was running. The library has since stopped showing "Up to date" and "Syncing your music…" above the songs: only a download or a problem is mentioned there. It also made the queue follow a song removed from one of two playlists that hold it, playback resume after an interruption, and an update no longer open with the rating prompt.

`scripts/check-engine.sh` passed, and the full suite passed on an iPhone 17 simulator running iOS 27.2, in a copy of the project with the player muted. Undoing the skipped formats, the returning song, the kept folder removals and the counting rule for the rating prompt each made the engine scenarios fail. The interruption was simulated with the system's notifications; a real call on an iPhone was not checked.

## App Store search review

On 2026-12-30 the live U.S. App Store showed Foldertone, still at 1.4.1 there, in none of the first 85 to 100 results of 21 searches such as "offline music player" and "flac player". Search suggestions in 12 countries show demand for music without ads, offline players and MP3 players, and hardly any for sync. So the subtitles name iCloud folders and no ads, the keywords carry offline and format words, and the first three frames show sync, no ads and formats. The word "free" stays in the description, because Guideline 2.3.7 keeps pricing out of names, subtitles and screenshots. The new subtitles, keywords and descriptions outside English and Russian have not been read by native speakers. Compare the rankings four weeks after 1.8.3 is on sale before changing them again.

## Release 1.8.3

Build 1, archived by `scripts/release.sh` from commit `a37c190` (tag `v1.8.3`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-30. Version 1.8.2 was withdrawn from review the same day before Apple reviewed it, so 1.8.3 also brings the changes of 1.6.0 to 1.8.2 to the App Store, and its version record was renamed. App Store Connect answered one localization write with a 500 after the upload; repeating the `scripts/asc.py` step finished it. Reading them back, all 47 version pages, names and subtitles matched `metadata/`, and the five new frames replaced the old screenshots. The physical checks in `release.md`, including a real call during playback, were not run for this build.

## Release 1.8.2

Build 1, archived by `scripts/release.sh` from commit `5b81f85` (tag `v1.8.2`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-26. Version 1.8.0 was withdrawn from review the same day before Apple reviewed it, and 1.8.1 was tagged but never uploaded, so 1.8.2 also brings the changes of 1.6.0 to 1.8.1 to the App Store, and the 1.8.0 version record was renamed. Reading them back, all 47 version pages matched `metadata/`. The six 6.1-inch App Store screenshots were replaced with the five 6.9-inch ones that `release.md` lists. The physical checks in `release.md` were not run for this build.

## Release 1.8.0

Build 1, archived by `scripts/release.sh` from commit `6541292` (tag `v1.8.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-16. Version 1.7.0 was withdrawn from review the same day before Apple reviewed it, so 1.8.0 also brings the changes of 1.6.0 and 1.7.0 to the App Store, and its version record was renamed. Reading them back, all 47 version pages matched `metadata/`. The same day it was withdrawn and submitted again with the same build to replace the five App Store screenshots, which still showed the interface before 1.6.0, with the six in `screenshots/`. The physical checks in `release.md` were not run for this build.

## Release 1.7.0

Build 1, archived by `scripts/release.sh` from commit `96d0f95` (tag `v1.7.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-15. Version 1.6.0 was withdrawn from review the same day before Apple reviewed it, so 1.7.0 also brings its icon, folder list and search to the App Store, and its version record was renamed. The review notes now name the cover search. The physical checks in `release.md`, including the cover search on an iPhone, were not run for this build.

## Release 1.6.0

Build 1, archived by `scripts/release.sh` from commit `44d211a` (tag `v1.6.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-14, then withdrawn unreviewed on 2026-12-15 in favor of 1.7.0. Version 1.5.0 was withdrawn from review the same day before Apple reviewed it, so 1.6.0 also carried its icon and native sheet polish, and its version record was renamed. The physical checks in `release.md` were not run for this build.

## Release 1.5.0

Build 1, archived by `scripts/release.sh` from commit `e195b8e` (tag `v1.5.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-12-12, then withdrawn unreviewed in favor of 1.6.0. It carried the sound-wave icon and the native sheet and Sources polish described below, with What's New in every App Store locale. The physical checks in `release.md` were not run for this build.

## Release 1.4.1

Build 1, archived by `scripts/release.sh` from commit `e267520` (tag `v1.4.1`) after CI passed on it, was uploaded and submitted for App Review on 2026-11-20 with the same app changes as 1.4.0. The release renamed the pulled 1.4.0 version record and wrote the App Store page in 46 more locales; reading them back afterwards, all 47 version pages and 47 app information localizations matched `metadata/`. App Review approved it and the App Store released it on 2026-11-23; the iTunes Lookup API then returned 1.4.1 with the localized description in the U.S., Russian, German and Japanese storefronts. The scheduled `publish-release.yml` run published the GitHub release `v1.4.1` the same day (Pacific time), and the website's release refresh recorded `v1.4.1` for its product page, whose screenshots and copy needed no change. Translations other than Russian have not been read by native speakers. The physical checks in `release.md` were not run for this build.

## Release 1.4.0

Build 1, archived by `scripts/release.sh` from commit `ab66c9b` (tag `v1.4.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-11-19. On 2026-11-20, while it was in review, the submission was cancelled so that the App Store page could ship in every language at once; the version record became 1.4.1 and 1.4.0 was never released. It adds the interface in every iOS language, recovery of Cyrillic tags truncated to the low byte of each UTF-16 code unit, and trimming of spaces around tag text. Russian, Arabic, German and Tamil were inspected on an iOS 26.5 simulator, Arabic mirrored right to left; translations other than Russian have not been read by native speakers. The physical checks in `release.md` were not run for this build.

## Release 1.3.0

Build 1, archived by `scripts/release.sh` from commit `0511237` (tag `v1.3.0`) after CI passed on it, was uploaded and submitted for App Review on 2026-11-18, set to release automatically after approval, and the App Store released it on 2026-11-19. It adds legacy tag encoding decoding. The scheduled run three and a half hours after release still saw 1.2.0 in the iTunes Lookup API, so the GitHub release `v1.3.0` was published by a manual run of `publish-release.yml`. Version 1.2.0, the first under `com.wiltodelta.foldertone`, was approved and on sale by then. The physical checks in `release.md` were not run for this build.

## Legacy tag encodings

AVFoundation reads an ID3 frame that declares ISO-8859-1 as Latin-1 and keeps every byte as a U+0000 to U+00FF scalar, so tags written in another code page are recoverable from the string; an earlier reading that it dropped bytes 0x80 to 0x9F came from printing invisible control characters. The shared `encodings` scenario decodes 16 title and artist pairs across Windows-1251, KOI8-R, Greek, Hebrew, Arabic, Thai, Shift-JIS, GBK, Big5, Korean, Central European, Turkish, Baltic and UTF-8 under six device language settings, keeps 13 Western titles unchanged, repairs stored Latin-1 gibberish, and imports Windows-1251, Shift-JIS and Western ID3v1 MP3s end to end; it fails when the repair is removed. It also restores seven title and artist pairs stored as the low byte of each UTF-16 code unit, keeps twelve ASCII titles such as `2:30`, `AC/DC` and `MC <3` unchanged, and imports such an ID3v1 MP3 end to end; it fails when that recovery is removed. An album padded with spaces and a tab imports trimmed, and the check fails without the trim. AVFoundation keeps the control characters that capitals А to П become. A held-out set of 38 further pairs decoded correctly except Latvian when no Baltic language is among the device languages, because the on-device recognizer does not know Latvian and the Western reading stays. Very short Chinese or Korean text can share bytes with the other language; the device language decides then.

## Move to `com.wiltodelta.foldertone`

Versions 1.0.0 through 1.1.1 shipped as `app.foldertone` (Apple ID 6832760685), outside the `com.wiltodelta.<app>` convention. On 2026-11-16 that record's listing (text, categories, review notes, five 6.1-inch screenshots, price and availability) was saved through the API, the app was removed from sale in all 175 territories and then removed in App Store Connect, which released the name. The new record (Apple ID 6835675011, SKU `wiltodelta-foldertone`, bundle ID `com.wiltodelta.foldertone`) received the same listing through the API, a free price and a review attachment zipped from `FoldertoneTests/Fixtures`. It is available in every territory except China mainland: App Store Connect blocks a new app's first submission there until a Security Assessment and an AI-generated content declaration are filed, which the old record had until 2027-01-31. Its first version is 1.2.0, so release tags stay sequential. Installed copies of the old app keep working but receive no updates; the new app starts with an empty library, because its container is separate. The XCTest suite and a Release device build pass with the new identifier, and the built app's `CFBundleIdentifier` is `com.wiltodelta.foldertone`. Earlier sections describe checks run under the old identifier.

Build 1 of 1.2.0, archived by `scripts/release.sh` from commit `fd5940d` (tag `v1.2.0`) after CI passed on it, was uploaded and attached to the new record's first version. Submission first failed until the account holder answered App Privacy (Data Not Collected), the age rating and Content Rights in the new record; `asc.py` then added the version to the empty review submission the failed run had left and submitted it on 2026-11-16, set to release automatically after approval. The physical checks in `release.md` were not run for this build.

## Release 1.1.1

Build 1, archived by `scripts/release.sh` from commit `2034eff` (tag `v1.1.1`) after CI passed on it, was uploaded, processed as valid and submitted for App Review on 2026-11-14, set to release automatically after approval, and the App Store released it on 2026-11-15. It carries only the empty library button glyph fix. The scheduled workflow published GitHub release `v1.1.1` eleven minutes after the App Store release date the lookup reports, and the site's release refresh deployed it in its next run, about five hours later, because GitHub skipped most scheduled runs that day. The physical checks in `release.md` were not run for this build.

## Release 1.1.0

Build 2 was removed from review on 2026-11-11 to add swipe-to-remove. Build 3, archived from commit `1d02706` after CI passed on it (tag `v1.1.0` moved there before publication), was uploaded and submitted for App Review on 2026-11-12 with the swipe line added to What's New, and the App Store released it on 2026-11-13 (GitHub release `v1.1.0`; the personal website now imports its library screenshots from that release); its archive carries none of the Debug launch arguments, including `--isolated-storage`. Version 1.1.0 build 2 was archived from commit `130362a` (tag `v1.1.0`) after CI passed on it, uploaded with Xcode-managed App Store signing, installed on the physical iPhone from the same archive, and submitted for App Review on 2026-11-11, set to release automatically after approval. Its archive contains the privacy manifest and a dSYM, targets iPhone only, and carries none of the Debug launch arguments, including `--library-folder`. The physical checks of the new behavior on that iPhone were requested but not yet reported.

## Swipe to remove and on-device runs

The library is a plain `List` so songs offer a native swipe-left Remove action; `testRowTogglesAndRemovedSongsReturn` removes a song by swiping and fails when the swipe action is missing. README screenshots captured after the change match the earlier ones in both appearances, after restoring the Play all glyph that a List label otherwise drops.

UI tests launch with `--isolated-storage`. After a full simulator run, the app container held only `UITestMusic`, the `app.foldertone.uitests` defaults suite and the synthetic `Sample music` folder, with no `Music` directory or `app.foldertone.plist`. On the physical iPhone, before the List change, the row toggle, removal and restore, and single-file tests passed; the picker and search tests failed on device differences (the privacy link is exposed as a link, the picker opened in a folder without Cancel, and search stays hidden until the list is pulled down), which the tests now handle. The suite has not yet been run on the iPhone after the List change; the owner chose simulator verification for this release.

## Empty library button glyph

After the List change in 1.1.0, the empty library's "Choose files or folders" button drew its folder glyph in the accent color, invisible on the prominent button, in a leading column apart from the title. The owner reported it from an iPhone on iOS 27.0.1, and a build of the 1.1.0 source showed the same on an iOS 26.5 simulator. The button now sets the `.titleAndIcon` label style, as Play all does; the same simulator shows a white glyph beside the title in light and dark appearances. Glyph color is not observable to XCUITest, so this rests on the screenshots; the fixed build has not yet been seen on a physical iPhone.

## Song taps, removed songs and the playing indicator

The shared `removed` scenario, run by XCTest and `scripts/check-engine.sh`, removes a song from a folder playlist and from All music, then syncs, renames and moves its file, copies the same audio under a new name, relaunches, cleans the cache and restores it. It fails when removals are ignored or when cache cleanup drops a removed song's local copy. `testRowTogglesAndRemovedSongsReturn` plays, pauses and resumes a song by tapping its row, removes another through the touch-and-hold menu, relaunches, and restores it from Folders > the folder > Removed Songs; it fails when a row tap always restarts the song. Two screenshots 0.4 seconds apart showed the playing waveform's layers changing. The song menu and Removed Songs screen were inspected in the light appearance on an iOS 26.5 simulator; dark appearance, VoiceOver and a physical iPhone were not checked for these screens.

## Missing covers

The shared `cover-matching` and `covers` scenarios run against canned answers, never the network. They fail when an ambiguous album, a compilation or another artist's album gives a cover, when an alias or an edition note prevents a match, when a busy service ends the search, and when found covers are lost by cleanup or a relaunch or kept after the search is turned off or their source is disconnected.

On 2026-12-15 the app on an iOS 27.2 simulator found the covers of three real tracks through the live services and kept the placeholder for an invented one. MusicBrainz was turning away half of the searches or more at the time, so this took about two minutes. The search has not been checked on an iPhone, including Low Data Mode.

## Release readiness

A local Release archive for version 1.0.0 builds with whole-module optimization and a dSYM. It contains `PrivacyInfo.xcprivacy` and none of the Debug launch arguments. Build 1 of version 1.0.0, archived from commit `2aabec2`, was exported with Xcode-managed App Store signing and uploaded to App Store Connect, where it processed as Ready to Submit and is attached to the 1.0.0 version. Its device family is iPhone only. Content rights (no third-party content), the 4+ age rating, and App Privacy (Data Not Collected) were answered by the account holder. Version 1.0.0 with build 1 was submitted on 2026-11-10 and released on the App Store on 2026-11-11 (`https://apps.apple.com/app/foldertone/id6832760685`). The physical checks in `release.md` were not run before submission, although the same commit's Release build is installed on the physical iPhone for them. Engine scenarios cover the iCloud Backup exclusion on local playback storage, and that check fails without the exclusion.

Version 1.0 targets iPhone only. An iPad simulator run passed the test suite but showed a stretched phone layout, so iPad is deferred and the earlier iPad references in this file do not describe a supported device.

## Simulator recovery

The original test simulator failed iOS data migration. It was removed and replaced with a clean task-owned simulator. The common CoreSimulator service was not restarted. Successful checks supersede the earlier boot-blocked results.

## Development signing

The Apple Development certificate is installed with its matching private key and the Apple WWDR G3 intermediate certificate. The identity is valid for team `K2GT9Q4S6U`; signing a temporary executable and verifying it with `codesign --verify --strict` succeeds. The project uses this team for automatic signing.

The Debug device build passes with automatic provisioning after Apple Account sign-in in Xcode and registration of the intended iPhone. The finished app passes `codesign --verify --deep --strict`. Its signed application identifier is `K2GT9Q4S6U.app.foldertone`; the generated wildcard development profile permits that identifier and includes the intended iPhone. Installation on the intended iPhone succeeds after enabling Developer Mode and unlocking the device. CoreDevice launches `app.foldertone`, and the device process list confirms the Foldertone executable is running. Real-provider import and physical playback remain separate checks.

## Physical-device checks

Real Files-provider permission grants, access after relaunch, iCloud-only downloads, external drives and network providers, device lock screen commands, background audio, and accessories still need testing on an iPhone with the user's chosen providers. Simulator results do not establish those hardware and account behaviors.

## App icon

The folder-and-Play icon was inspected in Icon Composer in Default, Dark, and Mono appearances, including the small preview strip. The signed Debug iOS build passes with `AppIcon` as its primary icon. The built app includes `Assets.car` and fallback iPhone/iPad PNGs, and its signature verifies after asset compilation. Home Screen caching and other system appearances have not been verified on the physical iPhone. The sound-wave mark that replaced Play was rendered with `ictool` in Default and Dark only; Mono and the physical Home Screen are not yet checked.

## Liquid Glass controls

The signed Debug device build and strict Swift formatting check pass after adopting native glass controls. The updated build installs over the existing app without removing its connected sources. Physical iPhone inspection covers the library and mini-player in light and dark appearances, playlist selection, playback and pause, opening and closing the expanded player, and maximum accessibility text size. The final expanded player was inspected in both appearances after restoring the opaque control-panel backing and limiting icon-only control scaling; scrolling exposes the timeline without metadata overlapping the controls. System appearance and the app's launch-time text-size override are restored after verification.

The iOS 17–25 material and button fallbacks compile behind availability checks but have not been rendered on an older physical device in this pass. Xcode 27.2 reports iOS 17.5 and 18.6 simulator runtimes as not available for download, so they cannot be rendered on a simulator on this Mac either. That earlier pass did not cover Increased Contrast, Reduce Transparency, VoiceOver, or landscape. The audit-fix simulator pass below supersedes its landscape and interaction limitations.


## UI audit fixes

The audit fixes were checked on a task-owned iPhone 17e simulator running iOS 26.5. First-boot migration completed after roughly nine minutes, including CoreLocationMigrator. The shared CoreSimulator service was not restarted. A short boot timeout was not evidence of a deadlock.

The native XCTest suite and standalone engine scenarios pass with the source-management changes. The UI suite was adapted to native search and a navigation-bar-scoped player Close button. Source-management negative variants fail when friendly source names, saved aliases, empty-name validation, source-kind validation, duplicate-source rejection, reconnect bookmarks, shared memberships, last-source cleanup, or original-file preservation are deliberately broken.

Rendered checks cover native navigation and search, the selected playlist's menu checkmark, a restored playlist selection and source alias after relaunch, source renaming, cancellation of the reconnect Files picker, and disconnect confirmation. Disconnecting a synthetic source removes its catalogue entries while retaining its original files. Engine tests cover successful reconnect, overlapping source retention, and saved-source restoration.

Library and queue share the same track-row layout. At maximum accessibility size, queue artwork is hidden and the Cyrillic artist name wraps as two complete words rather than splitting the last word across several lines. Light and dark rendering were inspected, including the dark queue at maximum accessibility size with Increase Contrast enabled. The landscape player at the largest standard text size exposes metadata, album, timeline, timestamps, and all transport controls without clipping. Close is in the leading cancellation position. Shuffle and repeat-all have explicit black or white active dots inside their glass button content, in addition to tint and accessibility values.

Raw simulator screenshot sampling found that default secondary text was too faint on the light library background. An explicit adaptive label color with controlled opacity replaces it for supporting text. The measured artist foreground in the corrected light library exceeds the normal-text contrast threshold. Queue contrast and active-mode markers are checked from the actual rendered surfaces, rather than inferred from semantic color names.

The shared native iOS design baseline is `~/Documents/GitHub/claude-config/docs/ios-apps.md`. It documents navigation, glass controls, accessibility, and verification expectations for the app family.

This pass does not establish VoiceOver operation, Reduce Transparency behavior, iPad layouts, or rendering of the iOS 17–25 fallbacks. The physical-provider and hardware limitations above still apply. No further physical-device testing was performed after the user requested simulator-only verification.

## Native sheet and Sources polish

A second audit on iPhone 17 and 17e simulators running iOS 27.2 compared every screen with the system apps. The Up next and Sources sheets now close with the system leading Close button that the player already used, and destructive Remove actions are red again: the library's accent tint had recolored them in the swipe and the context menu. Sources lists each action on its own row, shows the removed-song count before the chevron as a Settings value, and keeps source names in their written case. The rename field's explanation moved into its section footer, and an empty Removed Songs screen no longer repeats it. At the largest accessibility size the mini-player keeps its Play and Next glyphs at their capped size and wraps the title to two lines. The playlist header's song count reads as a localized plural to VoiceOver.

Light and dark renders were inspected on both devices, plus the mini-player at AX5. The UI tests close sheets through the navigation bar's Close button and check the Removed Songs row for its count; restoring the old badge or plain label made that check fail. On a host under load averages of 450 to 900, the 15 unit tests and three UI tests passed and one was skipped; the system Files picker in `testEmptyLibraryAndMusicPicker` did not appear within its ten seconds, while the same flow passed in this session's earlier captures. The iPhone 17 Pro Max and XXXL renders, VoiceOver, AX5 swipe and Sources renders, and a physical iPhone were not covered.
