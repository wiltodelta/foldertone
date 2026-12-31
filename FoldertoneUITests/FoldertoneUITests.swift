import XCTest

final class FoldertoneUITests: XCTestCase {
  @MainActor
  func testSingleFileStartsPlaybackWithoutCreatingPlaylist() {
    let app = launch("--empty-library", "--sample-file")
    let mini = app.buttons["openPlayer"]
    XCTAssertTrue(mini.waitForExistence(timeout: 20))
    expectation(
      for: NSPredicate(format: "label == %@", "Pause"), evaluatedWith: app.buttons["miniPlayPause"])
    waitForExpectations(timeout: 15)
    app.buttons["playlistPicker"].tap()
    XCTAssertFalse(app.buttons["Sample music"].exists)
    app.buttons["All Music"].tap()
    mini.tap()
    XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 5))
    attach(app, name: "Single file playback")
  }

  @MainActor
  func testEmptyLibraryAndMusicPicker() {
    let app = launch("--empty-library")
    XCTAssertTrue(app.staticTexts["A home for your music."].waitForExistence(timeout: 10))
    // The simulator exposes this SwiftUI Link as a button and an iPhone as a link.
    XCTAssertTrue(
      app.descendants(matching: .any)["privacyPolicy"].exists, app.debugDescription)
    attach(app, name: "Empty library")
    app.buttons["addMusic"].tap()
    let cancel = app.buttons["Cancel"]
    // The picker runs in its own process and can take well over ten seconds on a loaded host.
    XCTAssertTrue(
      app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Open'}")).firstMatch
        .waitForExistence(timeout: 30),
      "The Files picker must appear")
    if cancel.exists {
      cancel.tap()
    } else {
      // On an iPhone the picker can open inside a folder without Cancel; swipe its sheet away
      // from just above its Open button.
      let open = app.buttons["Open"].frame
      let window = app.coordinate(withNormalizedOffset: .zero)
      window.withOffset(CGVector(dx: open.midX, dy: open.minY - 12)).press(
        forDuration: 0.05,
        thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
    }
    XCTAssertTrue(app.staticTexts["A home for your music."].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLibrarySearchAndPlayback() throws {
    let app = launch("--empty-library", "--sample-library")
    let first = app.buttons["track-01 - Slow morning"]
    expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["playAll"])
    waitForExpectations(timeout: 20)
    app.buttons["playlistPicker"].tap()
    app.buttons["Sample music"].tap()
    try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    attach(app, name: "Library")
    let search = app.searchFields.firstMatch
    if !search.waitForExistence(timeout: 2) {
      // iPhone Duo folds default search into a Search button in its side column.
      app.buttons["Search"].tap()
    }
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("After the rain")
    XCTAssertTrue(app.buttons["track-03 - After the rain"].exists)
    XCTAssertFalse(first.exists)
    // Search sits at the bottom, where the mini-player would cover it, so a song started from
    // the results plays without the mini-player until search closes.
    app.buttons["track-03 - After the rain"].tap()
    let mini = app.buttons["openPlayer"]
    XCTAssertFalse(mini.waitForExistence(timeout: 3), "The mini-player covers active search")
    search.buttons.firstMatch.tap()
    app.buttons["close"].tap()
    XCTAssertTrue(mini.waitForExistence(timeout: 10), "Closing search brings the mini-player back")
    app.buttons["playAll"].tap()
    let playing = NSPredicate(format: "label == %@", "Pause")
    expectation(for: playing, evaluatedWith: app.buttons["miniPlayPause"])
    waitForExpectations(timeout: 15)
    // The mini-player's own button pauses and resumes; a tap must not fall through to a row.
    app.buttons["miniPlayPause"].tap()
    expectation(
      for: NSPredicate(format: "label == %@", "Play"), evaluatedWith: app.buttons["miniPlayPause"])
    waitForExpectations(timeout: 5)
    app.buttons["miniPlayPause"].tap()
    expectation(for: playing, evaluatedWith: app.buttons["miniPlayPause"])
    waitForExpectations(timeout: 5)
    mini.tap()
    XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 5))
    let position = app.sliders["Playback position"]
    XCTAssertTrue(
      (position.value as? String)?.contains("second") == true, position.debugDescription)
    try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    attach(app, name: "Now Playing")
    app.buttons["playerPlayPause"].tap()
    let paused = NSPredicate(format: "label == %@", "Play")
    expectation(for: paused, evaluatedWith: app.buttons["playerPlayPause"])
    waitForExpectations(timeout: 5)
    app.buttons["playerNext"].tap()
    XCTAssertTrue(app.staticTexts["02 - A little further"].waitForExistence(timeout: 5))
    app.buttons["toggleShuffle"].tap()
    XCTAssertEqual(app.buttons["toggleShuffle"].value as? String, "On")
    app.buttons["cycleRepeat"].tap()
    XCTAssertEqual(app.buttons["cycleRepeat"].value as? String, "Playlist")
    app.buttons["Up Next"].tap()
    XCTAssertTrue(app.navigationBars["Up Next"].waitForExistence(timeout: 5))
    app.buttons["closeUpNext"].tap()
    app.buttons["closePlayer"].tap()
    XCTAssertTrue(app.buttons["Shuffle"].waitForNonExistence(timeout: 5), "The player must close")
    app.buttons["playAll"].tap()
    mini.tap()
    XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons["toggleShuffle"].value as? String, "On")
    app.buttons["closePlayer"].tap()
    app.terminate()
    launch(into: app)
    expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["playAll"])
    waitForExpectations(timeout: 10)
    // Disconnecting a folder from its own screen also leaves that screen.
    app.buttons["sourceSettings"].tap()
    let source = app.buttons["source-Sample music"]
    XCTAssertTrue(source.waitForExistence(timeout: 5))
    source.tap()
    let rename = app.buttons["Rename"]
    XCTAssertTrue(rename.waitForExistence(timeout: 5))
    app.buttons["Disconnect"].tap()
    app.sheets.buttons["Disconnect"].tap()
    XCTAssertTrue(rename.waitForNonExistence(timeout: 10), "The folder's screen must close")
    XCTAssertFalse(source.exists, "The folder must be disconnected")
  }

  @MainActor
  func testRowTogglesAndRemovedSongsReturn() {
    let app = launch("--empty-library", "--sample-library")
    expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["playAll"])
    waitForExpectations(timeout: 20)
    app.buttons["playlistPicker"].tap()
    app.buttons["Sample music"].tap()
    let first = app.buttons["track-01 - Slow morning"]
    let state = app.buttons["miniPlayPause"]
    // The first tap plays the song; tapping the playing song pauses it, then resumes it.
    for (index, wanted) in ["Pause", "Play", "Pause"].enumerated() {
      first.tap()
      if index == 0 { XCTAssertTrue(state.waitForExistence(timeout: 10)) }
      expectation(for: NSPredicate(format: "label == %@", wanted), evaluatedWith: state)
      waitForExpectations(timeout: 10)
    }
    let second = app.buttons["track-02 - A little further"]
    second.press(forDuration: 1.2)
    XCTAssertTrue(app.buttons["Remove from Playlist"].waitForExistence(timeout: 5))
    attach(app, name: "Song menu")
    app.buttons["Remove from Playlist"].tap()
    XCTAssertTrue(second.waitForNonExistence(timeout: 5))
    app.terminate()
    launch(into: app)
    XCTAssertTrue(first.waitForExistence(timeout: 15))
    XCTAssertFalse(second.exists, "A removed song must not come back after relaunch")
    app.buttons["sourceSettings"].tap()
    let source = app.buttons["source-Sample music"]
    XCTAssertTrue(source.waitForExistence(timeout: 5))
    XCTAssertEqual(app.switches["findCovers"].value as? String, "1")
    attach(app, name: "Folders")
    source.tap()
    let removedSongs = app.buttons["removedSongs"]
    XCTAssertTrue(
      removedSongs.label.contains("1"), "The row counts removed songs: \(removedSongs.label)")
    removedSongs.tap()
    XCTAssertTrue(app.buttons["restore-02 - A little further"].waitForExistence(timeout: 5))
    attach(app, name: "Removed songs")
    app.buttons["restore-02 - A little further"].tap()
    XCTAssertTrue(app.staticTexts["No Removed Songs"].waitForExistence(timeout: 5))
    app.buttons["BackButton"].tap()
    app.buttons["BackButton"].tap()
    app.buttons["closeSources"].tap()
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    // Swiping a song left offers the same removal.
    let third = app.buttons["track-03 - After the rain"]
    third.swipeLeft()
    app.buttons["Remove"].tap()
    XCTAssertTrue(third.waitForNonExistence(timeout: 5))
    // Swiping a folder offers Disconnect, which asks first and then removes only the folder.
    app.buttons["sourceSettings"].tap()
    XCTAssertTrue(source.waitForExistence(timeout: 5))
    source.swipeLeft()
    app.buttons["Disconnect"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["Disconnect Sample music?"].waitForExistence(timeout: 5))
    attach(app, name: "Disconnect confirmation")
    app.sheets.buttons["Disconnect"].tap()
    XCTAssertTrue(source.waitForNonExistence(timeout: 10), "The folder must be disconnected")
  }

  @MainActor
  func testAlbumsAndArtists() {
    let app = launch("--empty-library", "--sample-albums")
    let harbor = app.buttons["album-Harbor"]
    XCTAssertTrue(harbor.waitForExistence(timeout: 20))
    harbor.tap()
    // The album plays by track number, against the order of the titles.
    let zenith = app.buttons["track-Zenith"]
    let anchor = app.buttons["track-Anchor"]
    XCTAssertTrue(zenith.waitForExistence(timeout: 5))
    XCTAssertLessThan(zenith.frame.minY, anchor.frame.minY)
    attach(app, name: "Album")
    app.buttons["playAll"].tap()
    let mini = app.buttons["openPlayer"]
    XCTAssertTrue(mini.waitForExistence(timeout: 10), "Pages below the library keep the player")
    mini.tap()
    let next = app.buttons["playerNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 5))
    next.tap()
    attach(app, name: "Album playing")
    // The player leads to the artist, whose page leads to the other album with its two discs.
    app.buttons["openArtist"].tap()
    XCTAssertTrue(next.waitForNonExistence(timeout: 5), "Opening the artist closes the player")
    XCTAssertTrue(
      mini.label.contains("Anchor"), "Next must follow the album's order, got \(mini.label)")
    let tides = app.buttons["album-Tides"]
    XCTAssertTrue(tides.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["track-Driftwood"].exists, "Songs without an album are listed too")
    attach(app, name: "Artist")
    tides.tap()
    XCTAssertTrue(app.staticTexts["Disc 2"].waitForExistence(timeout: 5))
    for _ in 0..<3 { app.buttons["BackButton"].firstMatch.tap() }
    app.buttons["allAlbums"].tap()
    XCTAssertTrue(tides.waitForExistence(timeout: 5))
    app.buttons["BackButton"].firstMatch.tap()
    let search = app.searchFields.firstMatch
    if !search.waitForExistence(timeout: 2) { app.buttons["Search"].tap() }
    search.tap()
    search.typeText("coast")
    let artist = app.buttons["artist-Coastline"]
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    attach(app, name: "Search")
    artist.tap()
    XCTAssertTrue(tides.waitForExistence(timeout: 5))
  }

  /// README screenshots; scripts/capture-screenshots.sh supplies the folder.
  @MainActor
  func testReadmeScreenshots() throws {
    guard let folder = ProcessInfo.processInfo.environment["FOLDERTONE_SCREENSHOT_FOLDER"] else {
      throw XCTSkip("Run through scripts/capture-screenshots.sh")
    }
    // The waits are generous: a busy Mac must not cost a capture.
    let app = launch("--empty-library", "--library-folder", folder)
    // Songs appear together, once the whole folder is indexed.
    XCTAssertTrue(app.buttons["playAll"].waitForExistence(timeout: 60))
    let fixtures = ProcessInfo.processInfo.environment["FOLDERTONE_SCREENSHOT_FIXTURES"]
    if fixtures != nil {
      app.buttons["playlistPicker"].tap()
      app.buttons["Road Trip"].tap()
      attach(app, name: "playlist")
    }
    app.buttons["playAll"].tap()
    let mini = app.buttons["openPlayer"]
    XCTAssertTrue(mini.waitForExistence(timeout: 60))
    expectation(
      for: NSPredicate(format: "label == %@", "Pause"), evaluatedWith: app.buttons["miniPlayPause"])
    waitForExpectations(timeout: 60)
    attach(app, name: "library")
    if let fixtures {
      let root = URL(fileURLWithPath: fixtures)
      XCUIDevice.shared.press(.home)
      let added = root.appending(path: "Road Trip/Night Tide/Blue Hour.mp3")
      try FileManager.default.copyItem(at: root.appending(path: "Blue Hour.mp3"), to: added)
      app.activate()
      let song = app.buttons["track-Blue Hour"]
      XCTAssertTrue(song.waitForExistence(timeout: 60))
      song.tap()
      sleep(2)
      attach(app, name: "new-song")
    }
    let albums = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'album-'"))
    XCTAssertTrue(albums.firstMatch.waitForExistence(timeout: 60))
    // Two albums with other colors, when the folder holds as many.
    for (name, index) in [("album", 2), ("player", 1)] {
      albums.element(boundBy: min(index, albums.count - 1)).tap()
      XCTAssertTrue(app.buttons["albumArtist"].waitForExistence(timeout: 60))
      app.buttons["playAll"].tap()
      sleep(3)
      if name == "player" {
        mini.tap()
        XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 60))
        sleep(2)
      }
      attach(app, name: name)
      if name == "album" { app.buttons["BackButton"].tap() }
    }
    if let fixtures {
      let formats = URL(fileURLWithPath: fixtures).appending(path: "Audio Formats")
      app.terminate()
      launch("--empty-library", "--library-folder", formats.path, into: app)
      XCTAssertTrue(app.buttons["playAll"].waitForExistence(timeout: 60))
      app.buttons["playlistPicker"].tap()
      app.buttons["Audio Formats"].tap()
      attach(app, name: "formats")
    }
  }

  /// Launches with --isolated-storage, so a run on a real iPhone never touches the owner's library.
  @MainActor @discardableResult
  private func launch(
    _ arguments: String..., into app: XCUIApplication = XCUIApplication()
  ) -> XCUIApplication {
    app.launchArguments = ["--isolated-storage"] + arguments
    app.launch()
    return app
  }

  @MainActor private func attach(_ app: XCUIApplication, name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
