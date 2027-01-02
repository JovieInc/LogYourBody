//
// PhotoCamera.swift
// LogYourBody
//
import AVFoundation
import Observation
import SwiftUI
import UIKit

/// The capture session. It lives on its own queue because starting one blocks.
final class PhotoCameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "com.logyourbody.photo-camera")
    private var completion: ((UIImage?) -> Void)?

    /// Starts on the camera asked for and returns it, or nil when there is none.
    func start(front: Bool) async -> AVCaptureDevice? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let device = use(front ? .front : .back)
                if device != nil, !session.isRunning { session.startRunning() }
                continuation.resume(returning: device)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            finish(nil)
        }
    }

    func take(mirrored: Bool, angle: CGFloat) async -> UIImage? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard session.isRunning, completion == nil,
                      let connection = output.connection(with: .video), connection.isActive else {
                    continuation.resume(returning: nil)
                    return
                }
                completion = { continuation.resume(returning: $0) }
                connection.mirror(mirrored)
                if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
                output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in finish(data.flatMap { UIImage(data: $0) }) }
    }

    /// A photo that never arrives still answers whoever asked for it.
    private func finish(_ image: UIImage?) {
        let done = completion
        completion = nil
        done?(image)
    }

    private func use(_ position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for old in session.inputs { session.removeInput(old) }
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        guard session.canAddInput(input) else { return nil }
        session.addInput(input)
        if session.outputs.isEmpty {
            guard session.canAddOutput(output) else { return nil }
            session.addOutput(output)
        }
        return device
    }
}

private extension AVCaptureConnection {
    func mirror(_ isOn: Bool) {
        guard isVideoMirroringSupported else { return }
        automaticallyAdjustsVideoMirroring = false
        isVideoMirrored = isOn
    }
}

/// The camera as the page sees it: whether it can show a picture, and why not.
@MainActor
@Observable
final class PhotoCamera {
    enum Phase: Equatable {
        case starting
        case live
        /// The person turned the camera off for LogYourBody.
        case off
        /// This device has no camera to use.
        case missing
    }

    private(set) var phase: Phase
    private(set) var isTaking = false
    @ObservationIgnored private let link = PhotoCameraSession()
    @ObservationIgnored private let authorizer: CameraAuthorizing
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var coordinator: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var following: NSKeyValueObservation?
    @ObservationIgnored private weak var layer: AVCaptureVideoPreviewLayer?

    init(phase: Phase = .starting, authorizer: CameraAuthorizing = LiveCameraAuthorizationAdapter.shared) {
        self.phase = phase
        self.authorizer = authorizer
    }

    var session: AVCaptureSession { link.session }

    /// Asks iOS once, then starts. Turning it on in Settings and coming back starts it too.
    func start(front: Bool) async {
        phase = Self.phase(isAvailable: authorizer.isCameraAvailable, status: authorizer.authorizationStatus())
        guard phase == .starting else { return }
        if authorizer.authorizationStatus() == .notDetermined, await !authorizer.requestAccess() {
            phase = .off
            return
        }
        device = await link.start(front: front)
        guard !Task.isCancelled else {
            link.stop()
            return
        }
        phase = device == nil ? .missing : .live
        follow()
    }

    func stop() {
        link.stop()
        following = nil
    }

    func take(mirrored: Bool) async -> UIImage? {
        guard phase == .live, !isTaking else { return nil }
        isTaking = true
        defer { isTaking = false }
        return await link.take(mirrored: mirrored, angle: coordinator?.videoRotationAngleForHorizonLevelCapture ?? 90)
    }

    nonisolated static func phase(isAvailable: Bool, status: AppAuthorizationState) -> Phase {
        guard isAvailable else { return .missing }
        switch status {
        case .authorized, .notDetermined: return .starting
        case .denied, .restricted, .unknown: return .off
        }
    }

    fileprivate func attach(_ layer: AVCaptureVideoPreviewLayer) {
        self.layer = layer
        follow()
    }

    /// Keeps the picture upright as an iPad turns.
    private func follow() {
        guard let device, let layer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        self.coordinator = coordinator
        Self.turn(layer, to: coordinator.videoRotationAngleForHorizonLevelPreview)
        following = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: .new) { [weak layer] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in
                if let layer { Self.turn(layer, to: angle) }
            }
        }
    }

    private static func turn(_ layer: AVCaptureVideoPreviewLayer, to angle: CGFloat) {
        guard let connection = layer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}

struct PhotoCameraPreview: UIViewRepresentable {
    let camera: PhotoCamera
    let isMirrored: Bool

    final class Surface: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.backgroundColor = .black
        if let preview = surface.preview {
            preview.session = camera.session
            preview.videoGravity = .resizeAspectFill
            camera.attach(preview)
        }
        return surface
    }

    func updateUIView(_ surface: Surface, context: Context) {
        surface.preview?.connection?.mirror(isMirrored)
    }
}
