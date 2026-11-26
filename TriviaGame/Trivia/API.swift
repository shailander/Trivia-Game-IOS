import Foundation

/// Loose JSON value: CMS payloads are deeply nested and optional, so read them by path instead of strict Codable.
nonisolated enum JSON: Decodable, Sendable {
    case object([String: JSON]), array([JSON]), string(String), number(Double), bool(Bool), null

    init(_ data: Data) throws { self = try JSONDecoder().decode(JSON.self, from: data) }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }

    subscript(key: String) -> JSON {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }

    var string: String? { if case .string(let s) = self { s } else { nil } }
    var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
    var double: Double? {
        switch self {
        case .number(let n): n
        case .string(let s): Double(s)
        default: nil
        }
    }
    var int: Int? { double.map { Int($0) } }
    var array: [JSON] { if case .array(let a) = self { a } else { [] } }
    var keys: [String] { if case .object(let o) = self { o.keys.sorted() } else { [] } }

    /// `custom_data` arrives as a JSON *string*; parse it (or pass through if already an object).
    var parsedIfString: JSON {
        guard let s = string, let v = try? JSON(Data(s.utf8)) else { return self }
        return v
    }
}

struct HTTPError: Error { let status: Int }

enum HTTP {
    @discardableResult
    static func send(_ url: URL, method: String = "GET", headers: [String: String] = [:],
                     body: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        return data
    }
}

func jsonObject(_ data: Data) throws -> [String: Any] {
    guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw HTTPError(status: -1) }
    return o
}

/// One helper per endpoint. ARCADE: raw token + gvs/gvn headers. LIVELIKE: Bearer token.
struct TriviaAPI {
    let s: LiveLikeSession

    private var bearer: [String: String] { ["Authorization": "Bearer \(s.accessToken)"] }

    private func arcadeHeaders(auth: Bool) -> [String: String] {
        var h = ["gvs": "\(TriviaConfig.gameCode)-\(TriviaConfig.version)",
                 "gvn": TriviaConfig.version.replacingOccurrences(of: ".", with: "")]
        if auth { h["Authorization"] = s.accessToken }
        return h
    }

    private func arcade(_ path: String, method: String = "GET", auth: Bool, body: [String: Any]? = nil) async throws -> Data {
        guard let url = URL(string: s.env.arcade + path) else { throw HTTPError(status: -1) }
        return try await HTTP.send(url, method: method, headers: arcadeHeaders(auth: auth), body: body)
    }

    /// Follows `next` links of a paginated `{ results, next }` response.
    private func pages(_ first: String, headers: [String: String]) async throws -> [JSON] {
        var next = URL(string: first)
        var all: [JSON] = []
        while let url = next {
            let page = try JSON(await HTTP.send(url, headers: headers))
            all += page["results"].array
            next = page["next"].string.flatMap(URL.init(string:))
        }
        return all
    }

    // MARK: Startup

    func application() async -> JSON? {
        guard let url = URL(string: "\(s.env.livelike)applications/\(s.clientId)/") else { return nil }
        return try? JSON(await HTTP.send(url))
    }

    func instanceList() async throws -> [JSON] {
        let url = "\(s.env.arcade)/v2/minigames/instances/\(s.gameId)/list/?application_id=\(s.clientId)&all=yes"
        do { return try await pages(url, headers: arcadeHeaders(auth: true)) }
        catch let e as HTTPError where e.status == 408 { return try await pages(url, headers: arcadeHeaders(auth: true)) }
    }

    func instanceDetails(_ instanceId: String) async throws -> JSON {
        try JSON(await arcade("/v2/minigames/\(s.gameId)/\(instanceId)/?application_id=\(s.clientId)", auth: false))
    }

    func programWidgets(_ programId: String) async throws -> [JSON] {
        try await pages("\(s.env.livelike)programs/\(programId)/widgets/?page_size=100", headers: [:])
    }

    func interactions() async throws -> [JSON] {
        guard let url = URL(string: "\(s.env.livelike)profiles/\(s.profileId)/widget-interactions/?widget_kind=text-quiz")
        else { return [] }
        return try JSON(await HTTP.send(url, headers: bearer))["interactions"]["text-quiz"].array
    }

    // MARK: Gameplay (fire and forget unless noted)

    func impression(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        Task { _ = try? await HTTP.send(url, method: "POST", headers: bearer) }
    }

    /// Returns nil on failure; the caller falls back to the local `is_correct`.
    func submit(_ answerUrl: String) async -> JSON? {
        guard let url = URL(string: answerUrl) else { return nil }
        return try? JSON(await HTTP.send(url, method: "POST", headers: bearer))
    }

    func credit(instanceId: String) {
        Task { _ = try? await arcade("/v1/minigames/trivia/credit/", method: "POST", auth: true,
                                     body: ["game_id": s.gameId, "instance_id": instanceId]) }
    }

    func gameCompleted(instanceId: String) {
        Task { _ = try? await arcade("/v1/minigames/game-completed/", method: "POST", auth: true,
                                     body: ["game_id": s.gameId, "instance_id": instanceId]) }
    }

    func analytics(_ payload: [String: Any]) async {
        _ = try? await arcade("/v1/minigames/analytics/", method: "POST", auth: true, body: payload)
    }
}
