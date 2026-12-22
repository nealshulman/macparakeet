import Foundation

enum DictationSpeed: String, CaseIterable {
    case instant = "Instant"
    case balanced = "Balanced"
    case thoughtful = "Thoughtful"

    static let key = "dictationReleaseSpeed"

    static func current(_ defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .balanced
    }

    var tailMilliseconds: Int {
        switch self {
        case .instant: 0
        case .balanced: 80
        case .thoughtful: 200
        }
    }

    var detail: String {
        switch self {
        case .instant: "Stop on release. Finish the last word before letting go."
        case .balanced: "Keep 80 ms of audio after release to catch word endings."
        case .thoughtful: "Keep 200 ms after release if you tend to let go early."
        }
    }
}
