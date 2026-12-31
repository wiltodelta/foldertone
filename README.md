# Foldertone

**Add a music folder once. New songs join the playlist by themselves.**

Foldertone is an offline music player for iPhone. Choose a folder in Files and
play every FLAC, ALAC, MP3, AAC, WAV or AIFF song in it, including tracks in
nested album folders.

Save a song to that folder in iCloud Drive from your Mac or another device, and
it’s in the playlist when you open Foldertone. It picks up changes while it’s
open, too. Your original files stay untouched.

Free, with no ads and no subscriptions. No tracking. No account required.

[**Download on the App Store**](https://apps.apple.com/app/apple-store/id6835675011?pt=129506087&ct=foldertone_github&mt=8)
 · iOS 17+ · iPhone
 · [Website](https://wiltodelta.com/projects/foldertone/)
 · by [Victor Kuznetsov](https://wiltodelta.com/)

[![Build](https://github.com/wiltodelta/foldertone/actions/workflows/build.yml/badge.svg)](https://github.com/wiltodelta/foldertone/actions/workflows/build.yml)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="screenshots/library-dark.png">
    <img src="screenshots/library.png" alt="Library with four albums, songs and the mini-player" width="300">
  </picture>
</p>

## From folder to playlist

The Road Trip folder contains four album folders. Adding Blue Hour to Night
Tide puts it in Road Trip the next time you open Foldertone.

<p align="center">
  <img src="screenshots/playlist.png" alt="Road Trip with 16 songs from four album folders" width="260">
  <img src="screenshots/new-song.png" alt="Road Trip with 17 songs, now playing Blue Hour" width="260">
</p>

## How it works

1. Choose a music folder through the system Files picker.
2. Its audio files, including every nested subfolder, appear in one flat playlist.
3. Press **Play All**. The compact player stays at the bottom; tap it for playback position, shuffle, repeat, and the queue. Play All and tapping a song keep the shuffle mode last chosen in the player.

Tap the playing song to pause it and tap again to resume; touch and hold a song to play it from the beginning or remove it, or swipe it left to remove it. A removed song stays in Files and stays out of the playlist until you restore it under Folders, in that folder's Removed Songs, or choose the file itself in Files.

Above the songs, a shelf of covers opens albums in their track order. Tap an artist or album name in the player, or find one with search, to open its page.

Each connected folder has a separate playlist. Choose among them with the playlist selector. Selecting one audio file starts it playing after its local copy is ready and does not create a playlist. Audio files can also open in Foldertone through the system document-opening flow.

The app supports multiple files and folders from On My iPhone, iCloud Drive, and connected Files providers, subject to the access those providers expose. It remembers the selected sources and playlist. Use Folders in the toolbar or in the playlist menu to open the connected sources; swipe one to disconnect it, or open it to rename, reconnect, or restore removed songs. Disconnecting leaves the original files in Files and keeps tracks shared with other sources.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="screenshots/player-dark.png">
    <img src="screenshots/player.png" alt="Now playing in the colors of the cover, with links to the artist and album, timeline, transport, shuffle, repeat and Up Next" width="300">
  </picture>
</p>

## Install

Get Foldertone free from the
[App Store](https://apps.apple.com/app/apple-store/id6835675011?pt=129506087&ct=foldertone_github&mt=8). It needs an
iPhone with iOS 17 or later. Tap **+**, choose a folder or songs in Files, and
press **Play All**.

## Your files stay yours

There is no account, no server of ours, no ads and no tracking. The only
requests the app makes look for missing covers, and they can be turned off; see
the [privacy policy](docs/privacy.md). It reads the folders and
files you choose and keeps local playback copies on the device, excluded from
iCloud Backup.

## Under the hood

- [How playback, metadata, covers and synchronization work](docs/internals.md)
- [Build, test and capture screenshots](docs/development.md)
- [Product behavior](docs/product.md) and [verification status](docs/verification.md)
- [App Store release procedure](docs/release.md)

## Help

Questions and problems go to the
[support page](https://wiltodelta.com/projects/foldertone/support/) or to this
repository's issues.

## License

[Apache License 2.0](LICENSE).

Made by [Victor Kuznetsov](https://wiltodelta.com/).
