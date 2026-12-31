# Product model

Foldertone is for listening to a personal collection of audio files. Its primary unit is a folder playlist: the user chooses a folder, sees its tracks, and starts listening.

## Library

The main screen uses a native navigation title, toolbar actions, a checked playlist picker, and system search within the current selection, which finds songs, artists and albums. A single prominent Play All acts on the filtered tracks and keeps the shuffle mode last chosen in the player, as does tapping a song; shuffle and repeat controls live only in the player. Each folder is a named playlist, with all nested audio flattened into the same list. All Music combines the sources without duplicating overlapping selections. The selected playlist is restored across launches, with All Music as the fallback after its source is disconnected. A list without songs says why: it is still syncing or downloading, its music is out of reach, its songs were removed, or its folder is empty. Search appears once there are songs to find. The app is iPhone-only. The privacy policy is linked from the empty library and the Folders sheet, with support beside it in Folders.

Tapping a song plays it; tapping the song that is playing pauses it, and tapping it again resumes. The playing song's waveform animates while it plays and holds still when paused or with Reduce Motion. Touching and holding a song offers Play from Beginning for the current song, which restarts it without changing the queue, and Remove from Playlist, or Remove from Library in All Music. Swiping a song left offers the same Remove action.

Removing a song never touches its file. Removing it from a folder playlist hides it there and from All Music unless another source holds it; removing it from All Music hides it from every source that holds it. Removed songs are remembered by their audio content, so syncing, renaming, moving or copying the same file again does not bring them back. Each source in the Folders sheet lists its Removed Songs, where a song can be restored. Choosing the song's own file again also brings it back, without returning it to a folder playlist it was removed from.

Choosing one audio file requests immediate playback once the local copy is ready. It does not create a folder playlist. The same behavior handles a file opened through the system document-opening flow.

## Albums and artists

A shelf of covers above the songs shows the albums of the selected playlist once there are two. In All Music its heading opens a grid of every album. An album's page shows its cover, artist, year and length, with the songs by disc and track number; an artist's page shows their albums by year and the songs that have no album. Both open from the shelf, search, a song's menu, and the artist and album names in the player. The library stays the only root screen, and the mini-player stays on every page.

Everything comes from the files' own tags. Songs with one album name and album artist are one album. Without an album artist, songs that share a folder are one album, shown as Various Artists when their artists differ, and folders by a single artist join, as two discs do. Guests after "feat." do not make another artist. A song without an artist has no artist page.

A folder playlist follows its folders. A folder that holds one album plays in album order, or by file name when the songs have no numbers; any other folder, like All Music, keeps its songs by title.

## App Store rating

After three songs play to the end, the app asks iOS to show its rating prompt, at once in the foreground or on the next return to it. It asks at most once per version and once in 90 days, and counts songs only while asking is allowed, so an update never opens with the prompt. iOS decides whether to show it.

## Languages

The interface follows the device language and covers every language iOS 26 offers its interface in; English regional variants use the English text. Strings live in the `Foldertone/Localizable.xcstrings` String Catalog, with plural forms for counts. Track, playlist and source names are shown as stored, never translated.

## Appearance

Controls use native Liquid Glass on iOS 26 and later: the native toolbar and search, playlist selector, Play All, mini-player, and expanded playback controls. Earlier supported iOS versions use standard button styles and system materials. Shared track rows use semantic text colors and hide decorative artwork at accessibility text sizes in both the library and queue. Nearby glass buttons share a glass effect container; buttons inside the mini-player use its single glass surface rather than stacking glass layers. Each mini-player button has a full 44-point touch target, and the whole bar takes touches, so a near miss never starts the track row scrolled behind it. The expanded player's control panel has an opaque backing to keep scrolling metadata from overlapping the controls. Its icon-only controls cap symbol scaling at the largest standard Dynamic Type size while retaining their accessibility labels. Active shuffle and repeat modes have a visible mark in addition to color.

### Covers

The player and the album page take the color that covers most of the cover and fade it into the background. `CoverTint` picks every shade by its luminance, so text keeps the same contrast whatever the cover is; with Increase Contrast the plain background returns. Buttons and selection stay in the app's purple. Music without a cover gets a tile with the initials of its album, in a color of its own that does not change.

## Player

A compact player exposes the current track, play/pause, and next. The expanded player shows the cover, title, artist, album with its year, playback position, previous/next, shuffle, repeat, and Up Next. Playback continues through screen locking and backgrounding, subject to the device audio session. Music that a call or another app interrupts resumes when iOS says it may; music the user paused stays paused.

In short landscape windows, the expanded player uses artwork beside scrollable metadata and a compact horizontal control strip. At accessibility text sizes, decorative landscape artwork is omitted to give the metadata more room. Closing the player uses the leading cancellation action. The mini-player leaves out its artwork at accessibility text sizes and stops growing at the second of them, so the list stays visible. Playback buttons and the timeline keep their left-to-right order in right-to-left languages, as their glyphs do.

Shuffle defines an order rather than choosing a random track independently at every transition. That allows a complete pass without unintended repeats and makes previous and next predictable. Repeat is a separate choice: off, playlist, or current track. While the playlist repeats, Up Next continues with its beginning.

## Source of truth

The connected folder determines playlist membership, minus the songs the user removed. A complete recursive scan updates additions, removals, filename changes, moves, and replaced audio. Each source has an independent persisted membership snapshot. Shared tracks can belong to multiple playlists.

A failed root or incomplete traversal does not establish deletion. Its last complete membership stays available and the status reports the problem. Cached audio provides playback while a source is temporarily unavailable. Confirmed removals update both the playlist and its playback queue before unreferenced local copies are removed.

Sources are managed under Folders, from the toolbar or playlist menu: one row per source, as in Folderframe, with Disconnect on a swipe and the rename, reconnect and Removed Songs actions on the source's own screen. Search uses the system's default placement, as Folderframe's does; while it is active the mini-player steps aside, since search then sits at the bottom where the mini-player would cover it, and returns when search closes. On iPhone Duo search folds into a Search button in the side column. Names come from the localized Files resource name, with technical File Provider Storage names presented as Files. A custom name affects only Foldertone and survives synchronization and reconnection. Reconnecting preserves the source and playlist identity, requires the same source kind, and rejects an already connected location. Disconnecting requires confirmation, removes only membership unique to that source, and never writes to or deletes original files. Shared tracks remain in other connected playlists. Source edits wait until synchronization finishes.

## Updating

```mermaid
flowchart TD
    A[File or folder change notification] --> B[Coalesce related events]
    C[Return to foreground] --> D[Read connected sources]
    B --> D
    D --> E{Complete readable source?}
    E -->|Yes| F[Reconcile flat playlist and metadata]
    E -->|No| G[Retain its previous snapshot and report status]
    F --> H[Persist index and update playback queue]
    G --> H
    H --> I[Remove unreferenced local copies]
```

File presenters are active only in the foreground. A foreground reconciliation catches missed background changes. An iCloud file still downloading is temporarily observed as an individual item so its completion can trigger another pass. A notification identifying a changed file bypasses the size/date cache check, including edits made by tag editors that preserve modification times.

## Format handling

AVFoundation performs decoding. Synthetic MP3, FLAC, AAC/M4A, ALAC, WAV, and AIFF fixtures exercise the importer, with embedded title, artist, album, and artwork in the tagged formats. A filename stands in for a missing title, and a cover found online or a tile with initials for missing artwork. Title, artist and album written in a legacy code page are decoded on the device: `TagText` scores each candidate code page by how word-like its reading is in its own script, uses the on-device language recognizer only to choose among code pages of the same alphabet, and keeps a Western reading unless another is clearly better. ASCII text with control characters or ";<=>?@" among letters is read as Cyrillic truncated to the low byte of each UTF-16 code unit; a space there also stands for Р, so only a leading one becomes Р again. Spaces and line breaks around a title, artist or album are trimmed after that recovery. A file without an artist tag stores an empty artist, which the interface shows as Unknown artist in the current language. Raising `LibraryStorage.metadataVersion` makes existing tracks reread their tags. A folder's files in a format iOS does not decode, such as MIDI or WMA, are skipped, since retrying cannot help; choosing one directly reports the failure. Other source failures are reported rather than silently presented as a successful empty playlist.

## Missing covers

`CoverFinder` runs after each foreground sync for tracks without an embedded cover, one album at a time, and is on by default; Find Missing Covers under Folders turns it off and removes what it found. It stops in the background and in Low Data Mode. The index keeps only embedded covers; found ones live in `covers.json` beside it and are laid over the tracks when the library is published, so a sync cannot lose them.

A wrong cover is worse than the placeholder. An album needs the same name and artist or artist alias, ignoring case, accents, guests and edition notes; a studio album wins over an EP, a single, a live album or a compilation, and several equal matches, such as Weezer's self-titled albums, give no cover. A track without an album tag uses the earliest official studio release that holds the song. A track without an artist is not searched. A miss is tried again after 30 days.

MusicBrainz allows one request a second and, when busy, turns away a large share of searches with 503, so `CoverFinder` spaces and repeats them; after eight refusals the search rests for a minute, and without a connection it waits for the next sync. MusicBrainz and the Cover Art Archive were chosen because the terms of Deezer, the iTunes Search API, Apple Music and Spotify forbid this use, and TheAudioDB requires a paid plan for App Store apps. Foldertone has been registered with MetaBrainz since 2026-12-15, on the [free tier for open-source software](https://metabrainz.org/supporters/account-type). Search needs no key or OAuth application, only the User-Agent that names the app, so the account's access token never belongs in this repository.
