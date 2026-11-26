import Foundation
import Security
import SwiftUI

/// Everything the game needs, produced by `initLiveLike()`. The game never creates or loads a profile itself.
struct LiveLikeSession: Sendable {
    let clientId: String
    let gameId: String
    let instanceId: String
    let env: ArcadeEnv
    let profileId: String
    let accessToken: String
    let nickname: String
    let customId: String
}

struct InitLiveLikeError: Error {}

/// The ONLY code that resolves the inputs and gets the LiveLike profile (REST, no SDK).
///
/// Inputs: launch arguments / host config override the configured defaults, e.g.
/// `-instanceId I-123 -accessToken eyJ...` (both spellings: `instanceId` / `instance_id`).
func initLiveLike() async throws -> LiveLikeSession {
    let clientId = input("clientId", "client_id") ?? TriviaConfig.clientId
    let gameId = input("gameId", "game_id") ?? TriviaConfig.gameId
    let instanceId = input("instanceId", "instance_id") ?? TriviaConfig.instanceId
    let passedToken = input("accessToken", "access_token")
    let env = TriviaConfig.env
    guard let url = URL(string: "\(env.livelike)applications/\(clientId)/profile/") else { throw InitLiveLikeError() }
    let storeKey = "livelike-user-auth-\(clientId)"

    func load(_ token: String) async throws -> [String: Any] {
        var profile = try jsonObject(await HTTP.send(url, headers: ["Authorization": "Bearer \(token)"]))
        profile["access_token"] = token // GET doesn't return it
        return profile
    }
    func create() async throws -> [String: Any] {
        try jsonObject(await HTTP.send(url, method: "POST"))
    }

    let profile: [String: Any]
    if let passedToken {
        profile = try await load(passedToken) // 401 fails init: the host asked for this user
    } else if let stored = Keychain.read(storeKey).flatMap({ try? jsonObject($0) }),
              let token = stored["access_token"] as? String, !token.isEmpty {
        do { profile = try await load(token) }
        catch let error as HTTPError where error.status == 401 { profile = try await create() }
    } else {
        profile = try await create()
    }

    guard let profileId = profile["id"] as? String, let token = profile["access_token"] as? String else {
        throw InitLiveLikeError()
    }
    if let data = try? JSONSerialization.data(withJSONObject: profile) { Keychain.write(storeKey, data) }

    return LiveLikeSession(
        clientId: clientId, gameId: gameId, instanceId: instanceId, env: env,
        profileId: profileId, accessToken: token,
        nickname: profile["nickname"] as? String ?? "",
        customId: profile["custom_id"] as? String ?? ""
    )
}

private func input(_ keys: String...) -> String? {
    keys.lazy.compactMap { UserDefaults.standard.string(forKey: $0) }.first { !$0.isEmpty }
}

/// Stored profile, same key/format as the LiveLike SDK (`livelike-user-auth-<clientId>`). Errors never fail init.
enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
    }

    static func read(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func write(_ key: String, _ data: Data) {
        SecItemDelete(query(key) as CFDictionary)
        var q = query(key)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// Host screen: runs init, then mounts the game with the session.
struct LiveLikeRoot: View {
    @State private var session: LiveLikeSession?
    @State private var failed = false

    var body: some View {
        Group {
            if let session {
                TriviaGameView(session: session)
            } else if failed {
                StatusView(icon: "exclamationmark.triangle.fill",
                           message: "Sorry, something went wrong. Please try again later.",
                           actionLabel: "Try again") { Task { await boot() } }
            } else {
                StatusView(icon: nil, message: nil)
            }
        }
        .task { await boot() }
    }

    private func boot() async {
        failed = false
        do { session = try await initLiveLike() } catch { failed = true }
    }
}
