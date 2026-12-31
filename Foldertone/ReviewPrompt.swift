import Foundation

/// Decides when Foldertone should ask iOS to show an App Store rating prompt.
enum ReviewPrompt {
  static let threshold = 3
  static let cooldown: TimeInterval = 90 * 24 * 60 * 60

  private static let countKey = "reviewPromptCompletedTracks"
  private static let lastVersionKey = "reviewPromptLastVersion"
  private static let lastDateKey = "reviewPromptLastDate"

  static var currentVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
  }

  /// Counts only while a prompt is allowed, so an update never opens with one: its own tracks
  /// have to finish first.
  static func recordCompletedTrack(
    defaults: UserDefaults = LibraryStorage.defaults,
    version: String = currentVersion,
    now: Date = Date()
  ) {
    guard isAllowed(defaults: defaults, version: version, now: now) else { return }
    defaults.set(defaults.integer(forKey: countKey) + 1, forKey: countKey)
  }

  static func consumePromptIfEligible(
    defaults: UserDefaults = LibraryStorage.defaults,
    version: String = currentVersion,
    now: Date = Date(),
    isolated: Bool = LibraryStorage.isolated
  ) -> Bool {
    guard !isolated, defaults.integer(forKey: countKey) >= threshold,
      isAllowed(defaults: defaults, version: version, now: now)
    else { return false }
    defaults.removeObject(forKey: countKey)
    defaults.set(version, forKey: lastVersionKey)
    defaults.set(now, forKey: lastDateKey)
    return true
  }

  /// Once per version, and not again within the cooldown.
  private static func isAllowed(defaults: UserDefaults, version: String, now: Date) -> Bool {
    guard !version.isEmpty else { return false }
    if defaults.string(forKey: lastVersionKey) == version { return false }
    if let lastDate = defaults.object(forKey: lastDateKey) as? Date,
      now.timeIntervalSince(lastDate) < cooldown
    {
      return false
    }
    return true
  }
}
