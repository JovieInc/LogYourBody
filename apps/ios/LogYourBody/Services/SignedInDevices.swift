//
// SignedInDevices.swift
// LogYourBody
//
import Foundation
import UIKit

/// The devices an account is signed in on, as far as the sign-in service says.
struct SignedInDevices {
    var sessions: [SessionInfo]
    /// False when the service didn't list the others, so the page never claims
    /// there are none.
    var isComplete: Bool
}

/// Names a device from the browser string it signed in with.
enum SignedInDeviceName {
    static let unknown = "Another device"

    static func name(userAgent: String?) -> String {
        guard let agent = userAgent?.lowercased() else { return unknown }
        if agent.contains("iphone") { return "iPhone" }
        if agent.contains("ipad") { return "iPad" }
        if agent.contains("android") { return "Android phone" }
        // Safari on iPad calls itself a Mac.
        if agent.contains("macintosh") { return "Mac or iPad" }
        if agent.contains("windows") { return "Windows PC" }
        return unknown
    }

    static func symbol(for name: String) -> String {
        switch name {
        case "iPhone", "Android phone": "iphone"
        case "iPad": "ipad"
        case "Mac or iPad", "Windows PC": "laptopcomputer"
        default: name.localizedCaseInsensitiveContains("iPad") ? "ipad" : "iphone"
        }
    }
}

/// One signed-in place, in the sign-in service's own words.
struct RemoteSession: Decodable {
    let id: String
    let token: String
    let userAgent: String?
    let createdAt: String?
    let updatedAt: String?

    /// The token stays here: pages know a session only by its id.
    func info(isCurrent: Bool) -> SessionInfo {
        SessionInfo(
            id: id, deviceName: SignedInDeviceName.name(userAgent: userAgent), deviceType: "", location: "", ipAddress: "",
            lastActiveAt: Self.date(updatedAt) ?? .distantPast, createdAt: Self.date(createdAt) ?? .distantPast,
            isCurrentSession: isCurrent
        )
    }

    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

@MainActor
extension AuthManager {
    private struct CurrentSession: Decodable {
        struct Session: Decodable { let id: String }
        let session: Session?
    }

    func fetchSignedInDevices() async throws -> SignedInDevices {
        guard let session = authSession else { throw AuthError.invalidToken }
        let here = SessionInfo(
            id: session.id, deviceName: UIDevice.current.name, deviceType: UIDevice.current.model, location: "", ipAddress: "",
            lastActiveAt: Date(), createdAt: session.issuedAt, isCurrentSession: true
        )
        guard let listed = try await remoteSessions() else {
            return SignedInDevices(sessions: [here], isComplete: false)
        }
        let current = try await sessionRequest("get-session").flatMap { try JSONDecoder().decode(CurrentSession?.self, from: $0) }
        guard let currentID = current?.session?.id else {
            return SignedInDevices(sessions: [here], isComplete: false)
        }
        let others = listed.compactMap { $0.id == currentID ? nil : $0.info(isCurrent: false) }
        return SignedInDevices(sessions: [here] + others, isComplete: true)
    }

    func signOutDevice(id: String) async throws {
        // Already gone is what was asked for.
        guard let session = try await remoteSessions()?.first(where: { $0.id == id }) else { return }
        guard try await sessionRequest("revoke-session", body: ["token": session.token]) != nil else {
            throw AuthError.networkError
        }
    }

    private func remoteSessions() async throws -> [RemoteSession]? {
        try await sessionRequest("list-sessions").map { try JSONDecoder().decode([RemoteSession].self, from: $0) }
    }

    /// Nil when the service says this sign-in may not ask; throws when it can't be reached.
    private func sessionRequest(_ path: String, body: [String: String]? = nil) async throws -> Data? {
        guard let token = await getAccessToken(), let base = URL(string: Configuration.authIssuer) else {
            throw AuthError.invalidToken
        }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await urlSession.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case .some(200...299): return data
        case 401, 403, 404: return nil
        default: throw AuthError.networkError
        }
    }
}
