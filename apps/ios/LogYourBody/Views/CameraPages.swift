//
// CameraPages.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum AddPhotoCopy {
    static let takePhoto = "Take a photo"
    static let matchLast = "Match your last photo"
    static let lastPhotoBehind = "Your last photo, shown faintly"
    static let switchCamera = "Switch camera"
    static let pickFromPhotos = "Pick from Photos"
    static let shutter = "Take the photo"
    static let stopTimer = "Stop the timer"
    static let cameraSettings = "Camera settings"
    static let timer = "Timer"
    static let showLast = "Show my last photo"
    static let mirror = "Mirror"
    static let keepIt = "Keep it"
    static let takeAgain = "Take it again"
    static let cameraOff = "The camera is off"
    static let cameraOffDetail = "Turn it on for LogYourBody in Settings, or pick a photo you have."
    static let noCamera = "There’s no camera here"
    static let noCameraDetail = "Pick a photo you already have."
    static let openSettings = "Open Settings"
    static let addPhoto = "Add a photo"
    static let taken = "Taken"
    static let today = "Today"
    static let changeDay = "Changes the day it was taken"
    static let save = "Save photo"
    static let saving = "Saving"
    static let pickAnother = "Pick another"
    static let tryAgain = "Try again"
    static let notSaved = "This photo isn’t saved yet"
    static let checkConnection = "Check your connection, then try again."
    static let signInAgain = "Sign in again, then save it."
    static let notReadable = "It can’t be read. Pick another one."
    static let freeUpSpace = "Free up some space on this device, then try again."
    static let saved = "Photo saved"

    static func timerText(_ seconds: Int) -> String {
        seconds == 0 ? "Off" : "\(seconds) s"
    }

    static func review(_ pose: PhotoPose, on date: Date) -> String {
        "\(pose.title), \(Calendar.current.isDateInToday(date) ? "today" : HomeV2PhotoDate.text(date))"
    }

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        calendar.isDateInToday(date) ? today : HomeV2PhotoDate.text(date)
    }
}

enum AddPhotoLayout {
    static let lastPhoto: Double = 0.42
    static let countdown: CGFloat = 112
    static let shutter: CGFloat = 66
    static let shutterRing: CGFloat = 78
    static let thumb: CGFloat = 36
    static let photoHeight: CGFloat = 480
    static let photoRadius: CGFloat = 22
    static let savingPhoto: Double = 0.6
    static let failedPhoto: Double = 0.45
    /// The header, the day, the buttons and the gaps around them.
    static let belowPhoto: CGFloat = 150
}

/// The last photo opens the library, the shutter takes one, the timer opens
/// the camera's settings.
struct PhotoShutterRow: View {
    let lastPhoto: UIImage?
    let isCounting: Bool
    let isEnabled: Bool
    let timer: Int
    let onLibrary: () -> Void
    let onShutter: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onLibrary) {
                thumb
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AddPhotoCopy.pickFromPhotos)
            .accessibilityIdentifier("progress_photo_camera_library")
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onShutter) {
                Circle()
                    .fill(HomeV2Tokens.Colors.ctaFill)
                    .frame(
                        width: isCounting ? AddPhotoLayout.shutter / 2 : AddPhotoLayout.shutter,
                        height: isCounting ? AddPhotoLayout.shutter / 2 : AddPhotoLayout.shutter
                    )
                    .frame(width: AddPhotoLayout.shutterRing, height: AddPhotoLayout.shutterRing)
                    .overlay { Circle().strokeBorder(HomeV2Tokens.Colors.ctaFill, lineWidth: 2) }
                    .opacity(isEnabled ? 1 : 0.5)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(isCounting ? AddPhotoCopy.stopTimer : AddPhotoCopy.shutter)
            .accessibilityIdentifier("progress_photo_camera_shutter")
            Button(action: onSettings) {
                Image(systemName: "timer")
                    .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
                    .foregroundStyle(timer == 0 ? HomeV2Tokens.Colors.secondary : HomeV2Tokens.Colors.ink)
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AddPhotoCopy.cameraSettings)
            .accessibilityValue("\(AddPhotoCopy.timer) \(AddPhotoCopy.timerText(timer))")
            .accessibilityIdentifier("progress_photo_camera_settings")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, HomeV2Tokens.Space.margin)
    }

    @ViewBuilder private var thumb: some View {
        let shape = RoundedRectangle(cornerRadius: HomeV2Tokens.DateTile.radius, style: .continuous)
        if let lastPhoto {
            Image(uiImage: lastPhoto)
                .resizable()
                .scaledToFill()
                .frame(width: AddPhotoLayout.thumb, height: AddPhotoLayout.thumb)
                .clipShape(shape)
        } else {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
    }
}

/// The photo just taken. It is kept or taken again; nothing is saved before that.
struct PhotoReviewPage: View {
    let photo: TakenPhoto
    let day: Date
    let closeIdentifier: String
    let onClose: () -> Void
    let onRetake: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(
                title: AddPhotoCopy.review(photo.pose, on: day), titleIdentifier: "progress_photo_review_title"
            ) {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: closeIdentifier, action: onClose
                )
            } trailing: {
                EmptyView()
            }
            Color.black
                .overlay { Image(uiImage: photo.image).resizable().scaledToFill() }
                .clipped()
                .aspectRatio(HomeV2PhotoLayout.stageRatio, contentMode: .fit)
                .accessibilityElement()
                .accessibilityLabel("The photo you took")
                .accessibilityIdentifier("progress_photo_review_plate")
            Spacer(minLength: HomeV2Tokens.Space.tight)
            SetupActionBar(
                quiet: SetupAction(
                    title: AddPhotoCopy.takeAgain, identifier: "progress_photo_review_retake", action: onRetake
                ),
                main: SetupAction(title: AddPhotoCopy.keepIt, identifier: "progress_photo_review_save", action: onKeep)
            )
        }
        .readerWidth(.media)
        .background(Color.black.ignoresSafeArea())
    }
}

/// No picture to show: says why, and both ways on.
struct CameraOffPage: View {
    let isMissing: Bool
    let closeIdentifier: String
    let onClose: () -> Void
    let onPick: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: nil) {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: closeIdentifier, action: onClose
                )
            } trailing: {
                EmptyView()
            }
            GeometryReader { geometry in
                ScrollView {
                    SetupQuestion(
                        title: isMissing ? AddPhotoCopy.noCamera : AddPhotoCopy.cameraOff,
                        detail: isMissing ? AddPhotoCopy.noCameraDetail : AddPhotoCopy.cameraOffDetail,
                        top: 0
                    )
                    .frame(maxWidth: SetupLayout.detailWidth + HomeV2Tokens.Space.inset * 2)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("progress_photo_camera_off")
                    .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            bar
        }
        .readerWidth(.form)
        .background { HomeV2WeaveBackdrop() }
    }

    private var bar: some View {
        let pick = SetupAction(
            title: AddPhotoCopy.pickFromPhotos, identifier: "progress_photo_attach_library_button", action: onPick
        )
        let settings = SetupAction(title: AddPhotoCopy.openSettings, identifier: "progress_photo_camera_open_settings") {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            openURL(url)
        }
        return SetupActionBar(quiet: isMissing ? nil : pick, main: isMissing ? pick : settings)
    }
}
