//
// ProfilePhotoUploaderTests.swift
// LogYourBodyTests
//
import XCTest
import UIKit
@testable import LogYourBody

final class ProfilePhotoUploaderTests: XCTestCase {
    private let ownership = AuthManager.ProfileSessionOwnership(subject: "user-1", generation: 1)
    private let photoURL =
        "https://photos.logyourbody.com/progress-photos/user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg"

    override func tearDown() {
        ProfilePhotoStubURLProtocol.handler = nil
        super.tearDown()
    }

    @MainActor
    private func makeUploader(
        ownsSession: @escaping @MainActor (AuthManager.ProfileSessionOwnership) -> Bool = { _ in true }
    ) -> ProfilePhotoUploader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProfilePhotoStubURLProtocol.self]
        return ProfilePhotoUploader(
            session: URLSession(configuration: configuration),
            apiBaseURL: "https://www.logyourbody.com",
            accessTokenProvider: { "test-token" },
            ownsSession: ownsSession
        )
    }

    @MainActor
    private func image() -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        return renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    @MainActor
    func testUploadRequestsTicketPutsJPEGAndReturnsPhotoURL() async throws {
        var requests: [(method: String, url: URL, body: Data, auth: String?)] = []
        ProfilePhotoStubURLProtocol.handler = { request in
            let body = ProfilePhotoStubURLProtocol.bodyData(request)
            requests.append((request.httpMethod ?? "", request.url!, body, request.value(forHTTPHeaderField: "Authorization")))
            if request.url?.path == "/api/auth/mobile/profile/photo" {
                let json: [String: Any] = [
                    "uploadUrl": "https://a1b2c3d4e5f607182930aabbccddeeff.r2.cloudflarestorage.com/lyb-progress-photos/key.jpg?X-Amz-Signature=abc",
                    "uploadMethod": "PUT",
                    "uploadHeaders": ["content-type": "image/jpeg"],
                    "objectKey": "progress-photos/user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg",
                    "photoUrl": self.photoURL,
                    "storagePath": "progress-photos/user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg",
                    "expiresIn": 300
                ]
                let data = try JSONSerialization.data(withJSONObject: json)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data())
        }

        let url = try await makeUploader().upload(image: image(), ownership: ownership)

        XCTAssertEqual(url, photoURL)
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].method, "POST")
        XCTAssertEqual(requests[0].auth, "Bearer test-token")
        let ticketBody = try XCTUnwrap(JSONSerialization.jsonObject(with: requests[0].body) as? [String: Any])
        XCTAssertEqual(ticketBody["contentType"] as? String, "image/jpeg")
        XCTAssertGreaterThan(ticketBody["byteSize"] as? Int ?? 0, 0)
        XCTAssertEqual(requests[1].method, "PUT")
        XCTAssertGreaterThan(requests[1].body.count, 0)
    }

    @MainActor
    func testUploadFailsWhenTicketEndpointRejectsToken() async {
        ProfilePhotoStubURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        do {
            _ = try await makeUploader().upload(image: image(), ownership: ownership)
            XCTFail("Expected notAuthenticated")
        } catch let error as ProfilePhotoUploadError {
            guard case .notAuthenticated = error else { return XCTFail("Unexpected error: \(error)") }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testUploadSurfacesUnavailableStorageMessage() async {
        ProfilePhotoStubURLProtocol.handler = { request in
            let data = try JSONSerialization.data(withJSONObject: ["message": "Profile photo cloud storage is not available."])
            return (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, data)
        }
        do {
            _ = try await makeUploader().upload(image: image(), ownership: ownership)
            XCTFail("Expected uploadFailed")
        } catch let error as ProfilePhotoUploadError {
            guard case .uploadFailed(let message) = error else { return XCTFail("Unexpected error: \(error)") }
            XCTAssertEqual(message, "Profile photo cloud storage is not available.")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testUploadRejectsAnUploadHostOutsideR2AndTheAPI() async {
        var putCount = 0
        ProfilePhotoStubURLProtocol.handler = { request in
            if request.httpMethod == "PUT" { putCount += 1 }
            let json: [String: Any] = [
                "uploadUrl": "https://evil.example.com/key.jpg",
                "uploadMethod": "PUT",
                "uploadHeaders": ["content-type": "image/jpeg"],
                "objectKey": "key.jpg",
                "photoUrl": self.photoURL,
                "storagePath": "key.jpg"
            ]
            let data = try JSONSerialization.data(withJSONObject: json)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }
        do {
            _ = try await makeUploader().upload(image: image(), ownership: ownership)
            XCTFail("Expected uploadFailed")
        } catch is ProfilePhotoUploadError {
            XCTAssertEqual(putCount, 0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class ProfilePhotoStubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func bodyData(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
