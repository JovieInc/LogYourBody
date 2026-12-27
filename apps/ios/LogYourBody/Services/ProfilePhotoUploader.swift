//
// ProfilePhotoUploader.swift
// LogYourBody
//
import UIKit

enum ProfilePhotoUploadError: LocalizedError {
    case notAuthenticated
    case imageConversionFailed
    case uploadFailed(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Please sign in to change your photo."
        case .imageConversionFailed:
            return "The selected photo could not be read. Choose another photo and try again."
        case .uploadFailed(let message):
            return message
        case .invalidResponse:
            return "The photo could not be uploaded. Check your connection and try again."
        }
    }
}

/// Uploads a profile photo through the first-party ticket endpoint, puts the
/// JPEG into the account's R2 profile folder, and returns its public URL.
@MainActor
final class ProfilePhotoUploader {
    private let session: URLSession
    private let apiBaseURL: String
    private let accessTokenProvider: @MainActor () async -> String?
    private let ownsSession: @MainActor (AuthManager.ProfileSessionOwnership) -> Bool

    init(
        session: URLSession = .shared,
        apiBaseURL: String = Configuration.apiBaseURL,
        accessTokenProvider: @escaping @MainActor () async -> String? = {
            await AuthManager.shared.getAccessToken()
        },
        ownsSession: @escaping @MainActor (AuthManager.ProfileSessionOwnership) -> Bool = {
            AuthManager.shared.ownsAccountSession($0)
        }
    ) {
        self.session = session
        self.apiBaseURL = apiBaseURL
        self.accessTokenProvider = accessTokenProvider
        self.ownsSession = ownsSession
    }

    func upload(image: UIImage, ownership: AuthManager.ProfileSessionOwnership) async throws -> String {
        guard ownsSession(ownership), let token = await accessTokenProvider(), ownsSession(ownership) else {
            throw ProfilePhotoUploadError.notAuthenticated
        }
        guard let imageData = await Self.prepareImageForUpload(image) else {
            throw ProfilePhotoUploadError.imageConversionFailed
        }
        let ticket = try await requestTicket(token: token, byteSize: imageData.count)
        guard ownsSession(ownership) else { throw ProfilePhotoUploadError.notAuthenticated }
        try await put(ticket: ticket, imageData: imageData)
        return ticket.photoUrl
    }

    private func requestTicket(token: String, byteSize: Int) async throws -> ProfilePhotoUploadTicket {
        let base = apiBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/auth/mobile/profile/photo") else {
            throw ProfilePhotoUploadError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.httpBody = try await Self.ticketRequestBody(byteSize: byteSize)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProfilePhotoUploadError.invalidResponse }
        if http.statusCode == 401 { throw ProfilePhotoUploadError.notAuthenticated }
        if http.statusCode == 503 {
            if let message = await Self.storageUnavailableMessage(from: data) {
                throw ProfilePhotoUploadError.uploadFailed(message)
            }
            throw ProfilePhotoUploadError.uploadFailed("Profile photo cloud storage is not available.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw ProfilePhotoUploadError.uploadFailed(
                "The photo could not be uploaded. Check your connection and try again."
            )
        }
        return try await Self.parseTicket(data)
    }

    private func put(ticket: ProfilePhotoUploadTicket, imageData: Data) async throws {
        try assertAllowedUploadURL(ticket.uploadURL)
        var request = URLRequest(url: ticket.uploadURL)
        request.httpMethod = ticket.uploadMethod
        request.httpBody = imageData
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        for (header, value) in ticket.uploadHeaders {
            request.setValue(value, forHTTPHeaderField: header)
        }
        if request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProfilePhotoUploadError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                throw ProfilePhotoUploadError.uploadFailed(text)
            }
            throw ProfilePhotoUploadError.uploadFailed(
                "The photo could not be uploaded. Check your connection and try again."
            )
        }
    }

    private func assertAllowedUploadURL(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            throw ProfilePhotoUploadError.uploadFailed("Photo upload is temporarily unavailable. Please try again.")
        }
        let apiHost = URL(string: apiBaseURL)?.host?.lowercased()
        let isCloudflareR2 = host == "r2.cloudflarestorage.com" || host.hasSuffix(".r2.cloudflarestorage.com")
        let isFirstPartyAPIHost = apiHost.map { host == $0 } ?? false
        guard isCloudflareR2 || isFirstPartyAPIHost else {
            throw ProfilePhotoUploadError.uploadFailed("Photo upload is temporarily unavailable. Please try again.")
        }
    }

    nonisolated private static func ticketRequestBody(byteSize: Int) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try JSONSerialization.data(withJSONObject: [
                "contentType": "image/jpeg",
                "byteSize": byteSize
            ])
        }.value
    }

    nonisolated private static func storageUnavailableMessage(from data: Data) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard let message = object?["message"] as? String, !message.isEmpty else { return nil }
            return message
        }.value
    }

    nonisolated private static func parseTicket(_ data: Data) async throws -> ProfilePhotoUploadTicket {
        try await Task.detached(priority: .userInitiated) {
            try ProfilePhotoUploadTicket.parse(data)
        }.value
    }

    nonisolated private static func prepareImageForUpload(_ image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            let orientedImage = image.fixedOrientation()
            let maxDimension: CGFloat = 2_048
            let size = orientedImage.size
            var targetSize = size
            if size.width > maxDimension || size.height > maxDimension {
                let scale = min(maxDimension / size.width, maxDimension / size.height)
                targetSize = CGSize(width: size.width * scale, height: size.height * scale)
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            if #available(iOS 12.0, *) {
                format.preferredRange = .extended
            }
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            let resizedImage = renderer.image { _ in
                orientedImage.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            return resizedImage.jpegData(compressionQuality: 0.85)
        }.value
    }
}

private struct ProfilePhotoUploadTicket: Sendable {
    let uploadURL: URL
    let uploadMethod: String
    let uploadHeaders: [String: String]
    let photoUrl: String

    static func parse(_ data: Data) throws -> ProfilePhotoUploadTicket {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let uploadURLString = json["uploadUrl"] as? String,
              let uploadURL = URL(string: uploadURLString),
              let photoUrl = json["photoUrl"] as? String, !photoUrl.isEmpty else {
            throw ProfilePhotoUploadError.invalidResponse
        }
        let method = (json["uploadMethod"] as? String)?.uppercased() ?? "PUT"
        guard method == "PUT" else { throw ProfilePhotoUploadError.invalidResponse }
        let headers = json["uploadHeaders"] as? [String: String] ?? [:]
        return ProfilePhotoUploadTicket(
            uploadURL: uploadURL, uploadMethod: method, uploadHeaders: headers, photoUrl: photoUrl
        )
    }
}
