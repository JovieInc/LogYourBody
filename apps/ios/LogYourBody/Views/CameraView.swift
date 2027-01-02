//
// CameraView.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum PhotoPose: String, CaseIterable, Identifiable {
    case front
    case side
    case back

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// A photo taken here, and what is known about how.
struct TakenPhoto {
    let image: UIImage
    let pose: PhotoPose
    let isMirrored: Bool
}

/// Takes one photo in the same pose as the last, which shows faintly behind.
struct CameraView: View {
    var previousPhotoURL: String?
    /// The day the photo goes on, when it isn't today.
    var day = Date()
    var closeIdentifier = "progress_photo_camera_cancel"
    var onOpened: () -> Void = {}
    var onOff: () -> Void = {}
    let onClose: () -> Void
    let onPicked: (AppPhotoAsset) -> Void
    let onKeep: (TakenPhoto) -> Void

    @State private var camera: PhotoCamera
    @State private var pose = PhotoPose.front
    @State private var taken: TakenPhoto?
    @State private var lastPhoto: UIImage?
    @State private var showsSettings = false
    @State private var showsLibrary = false
    @State private var countdown: Int?
    @State private var countdownTask: Task<Void, Never>?
    @AppStorage("photoCameraTimer") private var timer = 0
    @AppStorage("photoCameraShowsLast") private var showsLast = true
    @AppStorage("photoCameraMirror") private var isMirrored = false
    @AppStorage("photoCameraFront") private var usesFront = true
    @Environment(\.scenePhase) private var scenePhase

    /// Room under the picture for the poses and the shutter.
    private static let below: CGFloat = 176

    init(
        previousPhotoURL: String? = nil,
        day: Date = Date(),
        closeIdentifier: String = "progress_photo_camera_cancel",
        onOpened: @escaping () -> Void = {},
        onOff: @escaping () -> Void = {},
        onClose: @escaping () -> Void,
        onPicked: @escaping (AppPhotoAsset) -> Void,
        onKeep: @escaping (TakenPhoto) -> Void
    ) {
        self.previousPhotoURL = previousPhotoURL
        self.day = day
        self.closeIdentifier = closeIdentifier
        self.onOpened = onOpened
        self.onOff = onOff
        self.onClose = onClose
        self.onPicked = onPicked
        self.onKeep = onKeep
        _camera = State(initialValue: PhotoCamera(phase: AddPhotoFixture.current?.cameraPhase ?? .starting))
    }

    var body: some View {
        Group {
            if let taken {
                PhotoReviewPage(
                    photo: taken, day: day, closeIdentifier: closeIdentifier, onClose: onClose,
                    onRetake: { self.taken = nil }, onKeep: { onKeep(taken) }
                )
            } else if camera.phase == .off || camera.phase == .missing {
                CameraOffPage(
                    isMissing: camera.phase == .missing, closeIdentifier: closeIdentifier, onClose: onClose,
                    onPick: pickFromPhotos
                )
            } else {
                livePage
            }
        }
        .preferredColorScheme(.dark)
        .appPhotosPicker(isPresented: $showsLibrary, maxSelectionCount: 1, onStart: {}, onSelection: { assets in
            if let asset = assets.first { onPicked(asset) }
        })
        .task(id: "\(usesFront) \(scenePhase == .active) \(taken == nil)") { await run() }
        .task(id: previousPhotoURL) {
            #if DEBUG
            if let stand = AddPhotoFixture.lastPhoto {
                lastPhoto = stand
                return
            }
            #endif
            guard let previousPhotoURL else { return }
            lastPhoto = await ImageCacheService.shared.loadImage(from: previousPhotoURL)
        }
        .onChange(of: camera.phase) { _, phase in
            if phase == .off { onOff() }
            if phase == .live { onOpened() }
        }
        .onDisappear {
            cancelCountdown()
            camera.stop()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("progress_photo_camera")
    }

    private var livePage: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(
                title: previousPhotoURL == nil ? AddPhotoCopy.takePhoto : AddPhotoCopy.matchLast,
                titleIdentifier: "progress_photo_camera_title"
            ) {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: closeIdentifier, action: onClose
                )
            } trailing: {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.triangle.2.circlepath.camera", label: AddPhotoCopy.switchCamera,
                    identifier: "progress_photo_camera_switch"
                ) {
                    usesFront.toggle()
                    HapticManager.shared.selection()
                }
            }
            GeometryReader { geometry in
                let stage = HomeV2PhotoLayout.stage(
                    width: geometry.size.width, height: geometry.size.height, below: Self.below
                )
                VStack(spacing: 0) {
                    picture.frame(width: stage.width, height: stage.height).clipped()
                    Group {
                        if showsSettings { settings } else { controls }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .readerWidth(.media)
        .background(Color.black.ignoresSafeArea())
    }

    private var picture: some View {
        ZStack {
            Color.black
            if let stand = AddPhotoFixture.current?.livePicture {
                Image(stand).resizable().scaledToFill()
            } else {
                PhotoCameraPreview(camera: camera, isMirrored: isMirrored)
            }
            if showsLast, let lastPhoto {
                Image(uiImage: lastPhoto)
                    .resizable()
                    .scaledToFill()
                    .opacity(AddPhotoLayout.lastPhoto)
                    .blendMode(.screen)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(AddPhotoCopy.lastPhotoBehind)
                    .accessibilityIdentifier("progress_photo_camera_last")
            }
            if let countdown {
                Text("\(countdown)")
                    .font(HomeV2Tokens.Editor.display(size: AddPhotoLayout.countdown, weight: .medium, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityIdentifier("progress_photo_camera_countdown")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if showsSettings { showsSettings = false } }
    }

    private var controls: some View {
        VStack(spacing: HomeV2Tokens.Space.compact) {
            HomeV2Tabs(
                items: PhotoPose.allCases.map {
                    .init(id: $0, title: $0.title, identifier: "progress_photo_camera_\($0.rawValue)")
                },
                selection: $pose
            )
            PhotoShutterRow(
                lastPhoto: lastPhoto, isCounting: countdown != nil, isEnabled: camera.phase == .live && !camera.isTaking,
                timer: timer, onLibrary: pickFromPhotos, onShutter: shutter,
                onSettings: { showsSettings = true }
            )
        }
        .padding(.top, HomeV2Tokens.Space.row)
    }

    private var settings: some View {
        HomeV2PhotoPanel {
            HomeV2PanelChoice(
                title: AddPhotoCopy.timer, options: [0, 3, 10], selection: $timer, label: AddPhotoCopy.timerText,
                identifier: "progress_photo_camera_timer"
            )
            HomeV2PanelSwitch(
                title: AddPhotoCopy.showLast, isOn: $showsLast, identifier: "progress_photo_camera_show_last"
            )
            HomeV2PanelSwitch(title: AddPhotoCopy.mirror, isOn: $isMirrored, identifier: "progress_photo_camera_mirror")
        }
        .padding(.top, HomeV2Tokens.Space.tight)
        .accessibilityAction(.escape) { showsSettings = false }
    }

    // MARK: - Taking it

    private func run() async {
        guard AddPhotoFixture.current == nil else { return }
        guard scenePhase == .active, taken == nil else {
            cancelCountdown()
            camera.stop()
            return
        }
        await camera.start(front: usesFront)
    }

    private func pickFromPhotos() {
        cancelCountdown()
        #if DEBUG
        if AddPhotoFixture.current != nil {
            onPicked(AddPhotoFixture.asset())
            return
        }
        #endif
        showsLibrary = true
    }

    /// The same button stops a countdown that is running.
    private func shutter() {
        guard countdown == nil else {
            cancelCountdown()
            return
        }
        guard timer > 0 else {
            Task { await take() }
            return
        }
        countdownTask = Task {
            for left in stride(from: timer, to: 0, by: -1) {
                withAnimation { countdown = left }
                HapticManager.shared.selection()
                UIAccessibility.post(notification: .announcement, argument: "\(left)")
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            countdown = nil
            await take()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    private func take() async {
        #if DEBUG
        if AddPhotoFixture.current != nil {
            taken = TakenPhoto(image: AddPhotoFixture.asset().image, pose: pose, isMirrored: isMirrored)
            return
        }
        #endif
        guard let image = await camera.take(mirrored: isMirrored) else { return }
        HapticManager.shared.successAction()
        taken = TakenPhoto(image: image, pose: pose, isMirrored: isMirrored)
    }
}
