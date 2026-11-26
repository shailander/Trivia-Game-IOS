import UIKit

/// Common analytics pipeline: build event data at track time, batch per main-loop turn, fire and forget.
final class Analytics {
    private let api: TriviaAPI
    private let s: LiveLikeSession
    private let sessionId = UUID().uuidString
    private let startedAt = Date()
    private let customUserProperties: [String: Any]
    private let customDefaultEventProperties: [String: Any]
    private var buffer: [[String: Any]] = []
    private var flushScheduled = false
    private var sessionStopped = false
    private var disabled = false

    var instanceId: String
    var instanceName = "unknown"
    var language = "en"
    var appName = "", orgId = "", orgName = ""

    init(api: TriviaAPI, session: LiveLikeSession,
         customUserProperties: [String: Any], customDefaultEventProperties: [String: Any]) {
        self.api = api
        self.s = session
        self.instanceId = session.instanceId
        self.customUserProperties = customUserProperties
        self.customDefaultEventProperties = customDefaultEventProperties
    }

    func track(_ name: String, _ extra: [String: Any] = [:]) {
        guard !disabled else { return }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var data = customDefaultEventProperties.merging(extra) { $1 }.merging(defaultProperties) { $1 }
        data["event_name"] = name
        data["event_category"] = "interaction"
        data["created_at"] = formatter.string(from: Date())
        data["user_properties"] = userProperties
        buffer.append(["name": name, "data": data])
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in self?.flush() }
    }

    /// App backgrounded or game removed: `session_stop` at most once, flushed so it survives suspension.
    func stopSession() {
        guard !sessionStopped, !disabled else { return }
        sessionStopped = true
        track("session_stop", ["duration": Int(Date().timeIntervalSince(startedAt))])
        flush(keepalive: true)
    }

    /// Game removed: nothing it started may send events afterwards.
    func disable() {
        stopSession()
        disabled = true
    }

    private func flush(keepalive: Bool = false) {
        flushScheduled = false
        guard !buffer.isEmpty else { return }
        let events = buffer
        buffer = []
        let payload: [String: Any] = [
            "application_id": s.clientId, "user_uid": s.profileId, "game_id": s.gameId,
            "instance_id": instanceId, "game_code": TriviaConfig.gameCode, "events": events,
        ]
        let bg = keepalive ? UIApplication.shared.beginBackgroundTask() : .invalid
        Task { [api] in
            await api.analytics(payload)
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
        }
    }

    private var defaultProperties: [String: Any] {
        [
            "session_id": sessionId,
            "game_code": TriviaConfig.gameCode,
            "game_name": TriviaConfig.gameCode,
            "source_system": "arcade_frontend",
            "ll_app_id": s.clientId,
            "ll_app_name": appName,
            "ll_org_id": orgId,
            "ll_org_name": orgName,
            "ll_instance_id": instanceId,
            "ll_instance_name": instanceName,
            "language": language,
        ]
    }

    private var userProperties: [String: Any] {
        customUserProperties.merging([
            "ll_username": s.nickname.isEmpty ? "Anonymous" : s.nickname,
            "ll_user_id": s.profileId,
            "user_uid": s.profileId,
            "profile_id": "",
            "custom_id": s.customId,
            "is_new_user": NSNull(),
            "device_type": UIDevice.current.userInterfaceIdiom == .pad ? "Tablet (iOS)" : "Mobile",
            "browser": "Other", // native app, no browser
            "platform": "iOS",
            "country": Self.country,
        ]) { $1 }
    }

    // ponytail: iOS has no public time zone → country map, so this uses the device region. Ship a tz table if the dashboards need tz accuracy.
    private static let country: String = {
        guard let region = Locale.current.region?.identifier else { return "" }
        return Locale(identifier: "en_US").localizedString(forRegionCode: region) ?? ""
    }()
}
