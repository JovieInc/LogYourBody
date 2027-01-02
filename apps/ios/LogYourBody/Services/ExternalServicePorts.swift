//
// ExternalServicePorts.swift
// LogYourBody
//
// App-owned ports and thin adapters for platform SDK boundaries.
//

import AVFoundation
import Foundation
import LocalAuthentication
import Photos
import SwiftUI
import UIKit

protocol Glp1RemoteDataProviding {
    func fetchGlp1Medications(userId: String) async throws -> [Glp1Medication]
    func fetchGlp1DoseLogs(userId: String, limit: Int) async throws -> [Glp1DoseLog]
}

extension Glp1RemoteDataProviding {
    func fetchGlp1DoseLogs(userId: String) async throws -> [Glp1DoseLog] {
        try await fetchGlp1DoseLogs(userId: userId, limit: 100)
    }
}

protocol DexaResultRemoteDataProviding {
    func fetchDexaResults(userId: String, limit: Int) async throws -> [DexaResult]
}

protocol AnalyticsTracking {
    func start()
    func identify(userId: String?, properties: [String: String]?)
    func track(event: String, properties: [String: String]?)
    func reset()
    func isFeatureEnabled(flagKey: String) -> Bool
}

extension AnalyticsTracking {
    func identify(userId: String?) {
        identify(userId: userId, properties: nil)
    }

    func track(event: String) {
        track(event: event, properties: nil)
    }
}

protocol ErrorTrackingStarting {
    func start()
}

@MainActor
enum AppServicePorts {
    static var glp1RemoteDataProvider: Glp1RemoteDataProviding {
        ProductAPIClient.shared
    }

    static var dexaResultRemoteDataProvider: DexaResultRemoteDataProviding {
        ProductAPIClient.shared
    }

    static var analyticsTracker: AnalyticsTracking {
        AnalyticsService.shared
    }

    static var errorTracker: ErrorTrackingStarting {
        ErrorTrackingService.shared
    }
}

extension ProductAPIClient: Glp1RemoteDataProviding, DexaResultRemoteDataProviding {}
extension AnalyticsService: AnalyticsTracking {}
extension ErrorTrackingService: ErrorTrackingStarting {}

enum AppAuthorizationState: Equatable {
    case authorized
    case notDetermined
    case denied
    case restricted
    case unknown
}

enum AppBiometryType: Equatable {
    case none
    case faceID
    case touchID
}

enum BiometricAuthenticationResult: Equatable {
    case success
    case failure
    case unavailable
}

protocol BiometricAuthenticating: AnyObject {
    func availableBiometryType() -> AppBiometryType
    func authenticate(
        reason: String,
        cancelTitle: String?,
        fallbackTitle: String?,
        timeout: TimeInterval?,
        allowsDevicePasscode: Bool
    ) async -> BiometricAuthenticationResult
    func authenticateWithPasscode(reason: String) async -> BiometricAuthenticationResult
    func cancelCurrentAuthentication()
}

final class LocalBiometricAuthenticationAdapter: BiometricAuthenticating {
    static let shared = LocalBiometricAuthenticationAdapter()

    private var currentContext: LAContext?

    func availableBiometryType() -> AppBiometryType {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }

        switch context.biometryType {
        case .faceID:
            return .faceID
        case .touchID:
            return .touchID
        default:
            return .none
        }
    }

    func authenticate(
        reason: String,
        cancelTitle: String? = nil,
        fallbackTitle: String? = "",
        timeout: TimeInterval? = nil,
        allowsDevicePasscode: Bool = false
    ) async -> BiometricAuthenticationResult {
        let context = LAContext()
        context.localizedCancelTitle = cancelTitle
        context.localizedFallbackTitle = fallbackTitle ?? ""

        currentContext?.invalidate()
        currentContext = context

        let policy: LAPolicy = allowsDevicePasscode
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            currentContext = nil
            return .unavailable
        }

        let timeoutTask: Task<Void, Never>?
        if let timeout {
            timeoutTask = Task { [weak self, weak context] in
                let nanoseconds = UInt64(timeout * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
                guard !Task.isCancelled else { return }
                if let context, self?.currentContext === context {
                    context.invalidate()
                }
            }
        } else {
            timeoutTask = nil
        }

        let success = await withCheckedContinuation { continuation in
            context.evaluatePolicy(policy, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }

        timeoutTask?.cancel()
        if currentContext === context {
            currentContext = nil
        }

        return success ? .success : .failure
    }

    /// Goes straight to the device passcode, with no time limit while it is typed.
    func authenticateWithPasscode(reason: String) async -> BiometricAuthenticationResult {
        guard let passcode = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .devicePasscode, nil
        ) else { return .failure }
        let context = LAContext()
        currentContext?.invalidate()
        currentContext = context
        let success = await withCheckedContinuation { continuation in
            context.evaluateAccessControl(passcode, operation: .useItem, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
        if currentContext === context { currentContext = nil }
        return success ? .success : .failure
    }

    func cancelCurrentAuthentication() {
        currentContext?.invalidate()
        currentContext = nil
    }
}

struct AppPhotoAsset: Identifiable, Equatable {
    let id: String
    let data: Data
    let image: UIImage
    let localIdentifier: String?
}

protocol PhotoLibraryManaging {
    func authorizationStatus() -> AppAuthorizationState
    func weeklyLibraryAccess() -> WeeklyPhotoLibraryAccess
    func deleteAssets(localIdentifiers: [String]) async throws
    func saveImage(_ image: UIImage) async -> Bool
}

struct LivePhotoLibraryAdapter: PhotoLibraryManaging {
    static let shared = LivePhotoLibraryAdapter()

    /// Share exports use add-only authorization and await the actual Photos transaction.
    /// This adapter does not present alerts; the export coordinator owns feedback.
    @MainActor
    func saveShareCard(_ url: URL, whileOwned isCurrent: @escaping @MainActor () -> Bool) async -> SharePhotoSaveResult {
        await Self.saveShareCard(whileOwned: isCurrent, authorize: {
            var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
            switch status {
            case .authorized, .limited: return .authorized
            case .restricted: return .restricted
            default: return .denied
            }
        }, write: {
            await withCheckedContinuation { continuation in
                PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                } completionHandler: { success, _ in
                    continuation.resume(returning: success)
                }
            }
        })
    }

    @MainActor
    static func saveShareCard(
        whileOwned isCurrent: () -> Bool, authorize: () async -> AppAuthorizationState, write: () async -> Bool
    ) async -> SharePhotoSaveResult {
        guard isCurrent(), !Task.isCancelled else { return .cancelled }
        let authorization = await authorize()
        guard isCurrent(), !Task.isCancelled else { return .cancelled }
        switch authorization {
        case .authorized: return await write() ? .saved : .failed
        case .restricted: return .restricted
        default: return .denied
        }
    }

    func authorizationStatus() -> AppAuthorizationState {
        switch weeklyLibraryAccess() {
        case .authorized, .limited:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .unknown:
            return .unknown
        }
    }

    func weeklyLibraryAccess() -> WeeklyPhotoLibraryAccess {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized:
            return .authorized
        case .limited:
            return .limited
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .unknown
        }
    }

    /// The picker needs no permission, but taking an original out of Photos does.
    func deleteAssets(localIdentifiers: [String]) async throws {
        guard !localIdentifiers.isEmpty else { return }

        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        guard status == .authorized || status == .limited else { throw PhotoOriginalsError.noAccess }

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        guard fetchResult.firstObject != nil else { throw PhotoOriginalsError.noAccess }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(fetchResult)
        }
    }

    /// Recheck the captured account after an authorization prompt, before writing private pixels.
    @MainActor
    func saveImage(_ image: UIImage, whileOwned isCurrent: @escaping @MainActor () -> Bool) async -> Bool {
        await Self.saveAuthorizedImage(image, whileOwned: isCurrent, authorize: {
            let status = PHPhotoLibrary.authorizationStatus()
            if status == .authorized || status == .limited { return true }
            guard status == .notDetermined else { return false }
            let granted = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            return granted == .authorized || granted == .limited
        }, write: { UIImageWriteToSavedPhotosAlbum($0, nil, nil, nil) })
    }

    @MainActor
    static func saveAuthorizedImage(
        _ image: UIImage, whileOwned isCurrent: () -> Bool,
        authorize: () async -> Bool, write: (UIImage) -> Void
    ) async -> Bool {
        guard isCurrent() else { return false }
        guard await authorize(), isCurrent() else { return false }
        write(image)
        return true
    }

    func saveImage(_ image: UIImage) async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus()

        switch status {
        case .authorized, .limited:
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            return true
        case .notDetermined:
            let newStatus = await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization { authStatus in
                    continuation.resume(returning: authStatus)
                }
            }

            switch newStatus {
            case .authorized, .limited:
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                return true
            default:
                return false
            }
        default:
            return false
        }
    }
}

protocol CameraAuthorizing {
    var isCameraAvailable: Bool { get }
    func authorizationStatus() -> AppAuthorizationState
    func requestAccess() async -> Bool
}

struct LiveCameraAuthorizationAdapter: CameraAuthorizing {
    static let shared = LiveCameraAuthorizationAdapter()

    var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func authorizationStatus() -> AppAuthorizationState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .unknown
        }
    }

    func requestAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .video) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
