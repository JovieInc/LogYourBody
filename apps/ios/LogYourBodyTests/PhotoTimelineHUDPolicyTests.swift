//
// AccountDeletionAndShareCardTests.swift
// LogYourBodyTests
//
import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import SwiftUI
import UIKit
@testable import LogYourBody


final class PhotoTimelineHUDPolicyTests: XCTestCase {
    func testIllustrativeTorsoDefaultsResolveToBundledArtwork() {
        for stored in ["male", "female", "unexpected"] {
            let gender = WireframeAvatarMotion.presentation(stored: stored)
            let name = AvatarBodyFatCatalog.match(bodyFatPercentage: nil, gender: gender).assetName
            XCTAssertNotNil(UIImage(named: name)?.cgImage, "The Home torso asset \(name) must be bundled")
        }
    }

    func testIllustrativeTorsoFitsCompactStagesAndDoesNotStretchAcrossTablet() {
        let compact = CGSize(width: 320, height: 200)
        let portrait = HomeV2BodyStage.portraitSize(in: compact)
        XCTAssertGreaterThan(portrait.width, compact.width / 2)
        XCTAssertLessThan(portrait.width, compact.width)
        XCTAssertGreaterThan(portrait.height, compact.height / 2)
        XCTAssertLessThanOrEqual(portrait.height + HomeV2Tokens.Space.compact, compact.height)
        XCTAssertEqual(HomeV2BodyStage.portraitSize(in: .zero), .zero)
        let tablet = CGSize(width: 1_024, height: 540)
        XCTAssertLessThan(HomeV2BodyStage.portraitSize(in: tablet).width, tablet.width / 2)
    }

    func testPhotoTimelineHUDIsDefaultV1Surface() {
        XCTAssertTrue(PhotoTimelineHUDPolicy.defaultShowsPhotoTimelineHUD)
        XCTAssertTrue(PhotoTimelineHUDPolicy.shouldShowPhotoTimelineHUD())
        XCTAssertEqual(PaidAppSurfacePolicy.surface(), .photoTimelineHUD)
    }

    func testDefaultHomeModeDefaultsToAvatar() {
        XCTAssertEqual(Constants.defaultHomeModeKey, "defaultHomeMode")
        XCTAssertEqual(Constants.onboardingCompletedUserIdKey, "onboardingCompletedUserId")
        XCTAssertEqual(DefaultHomeMode.default, .avatar)
        XCTAssertEqual(DefaultHomeMode(storedValue: "photo"), .photo)
        XCTAssertEqual(DefaultHomeMode(storedValue: "unexpected"), .avatar)
        XCTAssertEqual(DefaultHomeMode.avatar.timelineMode, .avatar)
        XCTAssertEqual(DefaultHomeMode.photo.timelineMode, .photo)
        XCTAssertEqual(DefaultHomeMode(timelineMode: .avatar), .avatar)
        XCTAssertEqual(DefaultHomeMode(timelineMode: .photo), .photo)
    }

    func testAvatarBodyFatCatalogDoesNotTreatPercentageAsAMaleShape() {
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 16.4, gender: "male"),
            AvatarBodyFatCatalog.Match(sex: .male, bucket: 18)
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 20.2, gender: "male").assetName,
            "avatar_male_18"
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 80, gender: "male").bucket,
            18
        )
        XCTAssertFalse(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 16.4, gender: "male").badgeText.contains("%")
        )
    }

    func testAvatarBodyFatCatalogDoesNotTreatPercentageAsAFemaleShape() {
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 22.4, gender: "female"),
            AvatarBodyFatCatalog.Match(sex: .female, bucket: 28)
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 45.2, gender: "woman").assetName,
            "avatar_female_28"
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: 72, gender: "f").bucket,
            28
        )
    }

    func testAvatarBodyFatCatalogUsesSexSpecificDefaultsWhenBodyFatIsMissing() {
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: nil, gender: "male").assetName,
            "avatar_male_18"
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: nil, gender: "female").assetName,
            "avatar_female_28"
        )
        XCTAssertEqual(
            AvatarBodyFatCatalog.match(bodyFatPercentage: nil, gender: nil).assetName,
            "avatar_male_18"
        )
    }

    func testAvatarBodyFatAssetsHaveTransparentSourceBackgrounds() throws {
        let assetNames = AvatarBodyFatCatalog.Sex.male.buckets.map {
            AvatarBodyFatCatalog.Match(sex: .male, bucket: $0).assetName
        } + AvatarBodyFatCatalog.Sex.female.buckets.map {
            AvatarBodyFatCatalog.Match(sex: .female, bucket: $0).assetName
        }

        for assetName in assetNames {
            let image = try XCTUnwrap(UIImage(named: assetName), "\(assetName) should exist in the app asset catalog")
            let perimeterAlphaValues = try renderedPerimeterAlphaValues(for: image)

            XCTAssertTrue(
                perimeterAlphaValues.allSatisfy { $0 <= 4 },
                "\(assetName) should not retain the black source-image rectangle"
            )
        }
    }

    func testTimelinePhotoScrubLockKeepsBodyScoreOffTimeline() {
        XCTAssertEqual(TimelinePhotoScrubLock.version, "1.1.1")
        XCTAssertEqual(TimelinePhotoScrubLock.visibleMetricTitles, ["FFMI", "Weight", "Body Fat"])
        XCTAssertFalse(TimelinePhotoScrubLock.showsBodyScoreOnTimeline)
        XCTAssertFalse(TimelinePhotoScrubLock.showsIdleThumbnails)
        XCTAssertEqual(TimelinePhotoScrubLock.shareActionTitle, "Share")
        XCTAssertEqual(TimelinePhotoScrubLock.visibleControlPointSize, 32)
        XCTAssertEqual(JovieTokens.minimumHitTarget, 44)
        XCTAssertLessThan(
            TimelinePhotoScrubLock.visibleControlPointSize,
            JovieTokens.minimumHitTarget
        )
    }

    func testDashboardChromeKeepsGlassOnControlsNotCards() {
        XCTAssertFalse(DashboardChromePolicy.photoTimelineUsesSystemTabBar)
        XCTAssertTrue(DashboardChromePolicy.legacyDashboardUsesSystemTabBar)
        XCTAssertFalse(DashboardChromePolicy.appliesGlassToContentCards)
        XCTAssertTrue(DashboardChromePolicy.appliesGlassToInteractiveChrome)
        XCTAssertTrue(DashboardChromePolicy.usesNativeTabBarMinimizeOnScroll)
        XCTAssertEqual(PaidAppSurfacePolicy.surface(), .photoTimelineHUD)
        XCTAssertNotEqual(PaidAppSurfacePolicy.surface(), .weightLoggerMVP)
        XCTAssertNotEqual(PaidAppSurfacePolicy.surface(), .legacyFullDashboardBeta)
    }

    // Regression: the FFMI caption ("↓ −0.2 last 30d · Athletic") was clamped to one line and
    // truncated with an ellipsis in its 1/3-width cell. It must wrap (grow the cell) instead.
    @MainActor
    func testLaunchMetricCellWrapsLongCaptionInsteadOfTruncating() {
        // Narrowest supported phone (375pt) split into three cells with 16pt gutters and 8pt spacing.
        let cellWidth: CGFloat = (375 - 32 - 16) / 3

        func fittedHeight(caption: String) -> CGFloat {
            let host = UIHostingController(
                rootView: LaunchTimelineMetricCell(
                    title: "FFMI",
                    value: "22.0",
                    caption: caption,
                    accent: .teal,
                    action: {}
                )
            )
            return host.sizeThatFits(in: CGSize(width: cellWidth, height: .greatestFiniteMagnitude)).height
        }

        let singleLine = fittedHeight(caption: "Athletic")
        let longCaption = fittedHeight(caption: "↓ −0.2 last 30d · Athletic")

        XCTAssertGreaterThan(
            longCaption,
            singleLine,
            "A caption wider than its cell must wrap to a second line rather than truncate"
        )
    }

    // Regression: the paid Home metric cells used fixed point sizes, so Dynamic Type had no effect.
    @MainActor
    func testLaunchMetricCellTextScalesWithDynamicType() {
        func fittedHeight(_ size: DynamicTypeSize) -> CGFloat {
            let host = UIHostingController(
                rootView: LaunchTimelineMetricCell(
                    title: "Weight",
                    value: "181.0 lbs",
                    caption: "↓ −4.2 lbs last 30d",
                    accent: .purple,
                    action: {}
                )
                .environment(\.dynamicTypeSize, size)
            )
            return host.sizeThatFits(in: CGSize(width: CGFloat(360), height: CGFloat.greatestFiniteMagnitude)).height
        }

        let defaultHeight = fittedHeight(.large)
        let accessibilityHeight = fittedHeight(.accessibility3)

        XCTAssertGreaterThan(
            accessibilityHeight,
            defaultHeight * 1.3,
            "Metric cell text must grow with Dynamic Type, not stay at fixed point sizes"
        )
    }

    // Regression: on device, Weight and Body Fat captions read "lbs" and "%" (repeating the value's unit)
    // whenever there was no 30-day trend.
    func testMetricCaptionNeverFallsBackToABareUnit() {
        XCTAssertEqual(PhotoTimelineHUDPolicy.metricCaption(trend: "↓ −4.2 lbs last 30d"), "↓ −4.2 lbs last 30d")
        let fallback = PhotoTimelineHUDPolicy.metricCaption(trend: nil)
        XCTAssertEqual(fallback, "No 30d trend")
        for unit in ["lbs", "kg", "%"] {
            XCTAssertNotEqual(fallback, unit)
        }
    }

    func testPhotoTimelineHUDMetricStateCopyIsExplicit() {
        XCTAssertEqual(PhotoTimelineHUDPolicy.stateText(presence: .present), "Measured")
        XCTAssertEqual(
            PhotoTimelineHUDPolicy.stateText(presence: .interpolated, confidence: .medium),
            "Interpolated - medium confidence"
        )
        XCTAssertEqual(PhotoTimelineHUDPolicy.stateText(presence: .lastKnown), "Last known")
        XCTAssertEqual(PhotoTimelineHUDPolicy.stateText(presence: .missing), "Missing")
    }

    private func renderedPerimeterAlphaValues(for image: UIImage) throws -> [UInt8] {
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var alphaValues: [UInt8] = []
        alphaValues.reserveCapacity((width * 2) + (height * 2))

        for xValue in 0..<width {
            alphaValues.append(alphaValue(in: pixels, width: width, x: xValue, y: 0))
            alphaValues.append(alphaValue(in: pixels, width: width, x: xValue, y: height - 1))
        }

        for yValue in 0..<height {
            alphaValues.append(alphaValue(in: pixels, width: width, x: 0, y: yValue))
            alphaValues.append(alphaValue(in: pixels, width: width, x: width - 1, y: yValue))
        }

        return alphaValues
    }

    private func alphaValue(in pixels: [UInt8], width: Int, x: Int, y: Int) -> UInt8 {
        let bytesPerPixel = 4
        let index = (y * width + x) * bytesPerPixel + 3
        return pixels[index]
    }
}
