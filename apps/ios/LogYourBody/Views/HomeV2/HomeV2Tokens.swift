//
// HomeV2Tokens.swift
// LogYourBody
//
import SwiftUI

/// Geometry and type for the v2 surfaces, mirrored from the LogYourBody iOS
/// .pen tokens. Colours live in `HomeV2Palette` (Color+Theme.swift, a token home).
enum HomeV2Tokens {
    typealias Colors = HomeV2Palette

    enum Editor {
        static let familyName = "InterTight-Regular"

        static func display(size: CGFloat, weight: Font.Weight, relativeTo style: Font.TextStyle) -> Font {
            .custom(familyName, size: size, relativeTo: style).weight(weight)
        }
    }

    enum Metric {
        static let weight = Colors.ion
        static let bodyFat = Colors.ultra
        static let ffmi = Colors.mint
        static let steps = Colors.orange
        static let dose = Colors.dose
    }

    enum TypeSize {
        static let heroPhoto: CGFloat = 38
        static let heroMetricFirst: CGFloat = 84
        static let progressValue: CGFloat = 40
        static let lead: CGFloat = 18
        static let sheetValue: CGFloat = 60
        static let sheetTitle: CGFloat = 22
        static let title: CGFloat = 16
        static let body: CGFloat = 15
        static let secondary: CGFloat = 14
        static let caption: CGFloat = 13
        static let small: CGFloat = 12
        static let pageTitle: CGFloat = 32
        static let pageTitleLine: CGFloat = 38
        static let bigNumberBodyFat: CGFloat = 112
        static let bigNumberWeight: CGFloat = 104
        static let bigNumberUnitRatio: CGFloat = 0.4
    }

    enum Header {
        static let height: CGFloat = 52
        static let avatar: CGFloat = 30
        static let glyph: CGFloat = 20
        /// The touch area is 44; this keeps the 30 point photo on the page margin.
        static let iconInset: CGFloat = (JovieTokens.minimumHitTarget - avatar) / 2
    }

    enum DateTile {
        static let side: CGFloat = 34
        static let radius: CGFloat = 9
    }

    enum Composer {
        static let height: CGFloat = 52
        static let radius: CGFloat = 26
        static let sideInset: CGFloat = 16
        static let bottomInset: CGFloat = 34
        static let keyboardGap: CGFloat = 12
        static let buttonHeight: CGFloat = 28
    }

    /// The main action button sits bottom right.
    enum MainAction {
        static let trailing: CGFloat = 20
        static let bottom: CGFloat = 44
    }

    enum Space {
        static let dayZeroTop: CGFloat = 72
        static let heroTop: CGFloat = 40
        static let margin: CGFloat = 24
        static let inset: CGFloat = 20
        static let compact: CGFloat = 16
        static let row: CGFloat = 12
        static let tight: CGFloat = 8
        static let hairline: CGFloat = 1
    }

    static let photoAspectRatio: CGFloat = 4.0 / 5.0
    static let rowHeight: CGFloat = 52
    static let chartHeight: CGFloat = 150
    static let progressChartHeight: CGFloat = 180
    static let rowHeightWithSubline: CGFloat = 60
    static let thumbSize = CGSize(width: 32, height: 40)
    static let thumbRadius: CGFloat = 8
    static let photoSlotHeight: CGFloat = 128
    static let photoSlotRadius: CGFloat = 12
}

/// One body-stage frame. A photo, an empty day, a load, a failed load and
/// offline all use it. Presentation does not change the budget.
enum HomeV2StagePresentation: Equatable, CaseIterable {
    case photo
    case noPhoto
    case loading
    case failedLoad
    case offline
}

enum HomeV2StageReservation {
    /// UI tests pass this to show the failed-load stage without a network error.
    static let photoLoadFailedFixtureArgument = "-lybUITestHomeV2PhotoLoadFailedFixture"

    /// Home's reader is the scroll viewport above the pinned check-in dock.
    /// `stageHeight` subtracts that dock inside `belowPhotoHeight`, so the
    /// reservation adds it back. The stage stays 4:5 when the column can hold
    /// it and drops only to the short-screen floor. Presentation does not
    /// change the budget: a width-only 4:5 frame would overflow a short screen.
    static var dockAllowance: CGFloat {
        JovieTokens.controlHeight + HomeV2Tokens.Space.tight * 2
    }

    static var photoLoadFailedFixture: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains(photoLoadFailedFixtureArgument)
        #else
        false
        #endif
    }

    static func size(
        width: CGFloat,
        contentHeight: CGFloat,
        presentation: HomeV2StagePresentation = .photo,
        spaceBelowStage: CGFloat? = nil
    ) -> CGSize {
        switch presentation {
        case .photo, .noPhoto, .loading, .failedLoad, .offline:
            break
        }
        let safeWidth = sanitized(width)
        let safeContent = sanitized(contentHeight)
        guard safeWidth > 0, safeContent > 0 else {
            return CGSize(width: safeWidth, height: 0)
        }
        let stageBudget = spaceBelowStage.map { safeContent - sanitized($0) } ?? (safeContent + dockAllowance)
        let height = HomeV2Layout.stageHeight(
            width: safeWidth,
            height: stageBudget + HomeV2Layout.belowPhotoHeight
        )
        return CGSize(width: safeWidth, height: sanitized(height))
    }

    private static func sanitized(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(value, 0) : 0
    }
}

extension View {
    /// Apply a size already returned by `HomeV2StageReservation.size`. Callers
    /// pass the content height there; this does not recompute a width-only 4:5.
    func homeV2ReservedStage(_ stage: CGSize) -> some View {
        frame(width: stage.width, height: stage.height)
    }
}
