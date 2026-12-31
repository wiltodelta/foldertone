# How Foldertone works inside

The behavior a listener sees is in [product.md](product.md).

## Playback and metadata

The AVFoundation player handles MP3, FLAC, AAC/M4A, ALAC, WAV, and AIFF. The test bundle includes real synthetic samples for these codecs, including tagged MP3, FLAC, AAC, and ALAC. Codec decoding and tags are checked separately from physical-device playback.

Track titles, artists, album artists, albums, track and disc numbers, years, and embedded covers are read from file metadata. A file without a title uses its filename. A file without cover art gets a cover found online, or a tile with the initials of its album. Covers are downsampled for display. The reader uses the full AVFoundation metadata collection so Vorbis text tags in FLAC are included, with a bounded RFC 9639 PICTURE parser for embedded FLAC covers that AVFoundation omits. Tags written in an old code page, such as Windows-1251 Cyrillic, Shift-JIS, GBK, Big5 or Korean, Greek, Hebrew, Arabic, Thai and Central European pages, are decoded from the bytes AVFoundation reads as Latin-1; the reading whose words look real in their own script wins, with the device's languages breaking ties, and Western text stays as written. Cyrillic that a tagger stored as the low byte of each UTF-16 character, so that "Что ты" reads as "'B> BK", is restored too.

The interface is localized into every language iOS offers, from `Foldertone/Localizable.xcstrings`.

Shuffle builds an order containing each track once. Repeat can be off, repeat the playlist, or repeat one track. The player supports seeking, previous/next, an editable playback position through lock screen commands, background audio that resumes after a call, and a visible **Up Next** queue. Source changes update a playing playlist’s queue as well as its visible tracks.

### Missing covers

For tracks without an embedded cover, `CoverFinder` looks the album up in [MusicBrainz](https://musicbrainz.org) and downloads its front cover from the [Cover Art Archive](https://coverartarchive.org). It runs by itself after a sync, in the foreground, and sends only the artist with the album, or with the title when there is no album tag. Names must match; an ambiguous album keeps the placeholder. **Find Missing Covers** under Folders turns the search off and removes the covers it found. Music files are never changed.

## Folder synchronization

Adding, deleting, renaming, moving, and replacing music anywhere in a connected folder updates its flat playlist. The index stores a complete snapshot for each source. Overlapping folder and individual-file selections share tracks without duplicating them in the combined library. Matching audio moved within the same folder tree retains its track identity and offline copy; filename-based titles update after a rename.

The app subscribes to `NSFilePresenter` changes while in the foreground, coalesces bursts into one sync, and performs a full reconciliation when returning to the foreground. There is no periodic folder polling. Pending iCloud downloads get temporary file observers so completion can trigger import. An explicit file-change notification invalidates that file’s cached fingerprint even when its size and modification date are unchanged. Pull down to request an immediate retry.

A successful complete scan removes missing tracks. A failed root or incomplete directory traversal keeps the previous snapshot; temporary loss of access is not treated as deletion. If an existing file cannot be decoded, its last playable copy is kept and the source status reports the failure. Audio in a format iOS does not decode, such as MIDI or WMA, is skipped when a folder holds it. Unused local audio and cover copies are cleaned up after playback state is reconciled. Local copies and the index are excluded from iCloud Backup because the originals stay in Files. Original files are only read.

Previously saved single-folder bookmarks, multi-source bookmarks, and the original array-based track index are migrated. Their tracks remain available if a source is unavailable during the first reconciliation.
