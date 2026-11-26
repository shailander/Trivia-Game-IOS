import Foundation

enum ArcadeEnv: String, Sendable {
    case development, staging, production

    var arcade: String {
        switch self {
        case .development: "https://arcade-dev-backend.livelikecdn.com"
        case .staging: "https://arcade-staging-backend.livelikecdn.com"
        case .production: "https://arcade-backend.livelikecdn.com"
        }
    }

    /// Trailing slash on purpose: paths are appended directly.
    var livelike: String {
        switch self {
        case .development: "https://cf-blast-qa.livelikecdn.com/api/v1/"
        case .staging: "https://cf-blast-staging.livelikecdn.com/api/v1/"
        case .production: "https://cf-blast.livelikecdn.com/api/v1/"
        }
    }
}

enum TriviaConfig {
    static let env = ArcadeEnv.production
    static let clientId = "B9CeMpt1IaCSmkKJh4tszF9UO51sN0df4Gk2Wd6G"
    static let gameId = "G-01J98XY718P2DYDE12CFXWCBBY"
    static let instanceId = "I-01M86GR79DY7VW6HSEFZ3XZKZ1"

    static let gameCode = "trivia"
    static let version = "1.24.0" // keep in sync with livelike/arcade.json
    static let noAttempt = "NO_ATTEMPT"
}

func parseISODate(_ string: String?) -> Date? {
    guard let string, !string.isEmpty else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: string) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: string)
}
