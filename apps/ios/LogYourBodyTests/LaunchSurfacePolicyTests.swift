//
// LaunchAndBodyCompositionTests.swift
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


final class LaunchSurfacePolicyTests: XCTestCase {
    #if DEBUG
    @MainActor
    func testStateFixturesDisableAnimationsForReplayAndOnboarding() {
        for fixture in ["-lybUITestChatReplayFixture", "-lybUITestBodyScoreOnboardingFixture"] {
            XCTAssertTrue(LogYourBodyApp.usesDeterministicUITestAnimations(arguments: [fixture]), fixture)
            XCTAssertTrue(LogYourBodyApp.usesDeterministicUITestAnimations(arguments: ["app", fixture, "other"]), fixture)
        }
    }

    @MainActor
    func testOrdinaryLaunchesAndOtherFixturesKeepAnimationTiming() {
        for arguments in [[], ["app"], ["-lybUITestPhotoTimelineHUDFixture"], ["-lybUITestChatReplayFixtureExtra"]] {
            XCTAssertFalse(LogYourBodyApp.usesDeterministicUITestAnimations(arguments: arguments))
        }
    }
    #endif

    // Regression: Home chrome text (title, date pill, empty states) used fixed point sizes.
    @MainActor
    func testScaledSystemFontMatchesApprovedSizeByDefaultAndGrowsWithDynamicType() {
        func height<V: View>(_ view: V, _ size: DynamicTypeSize) -> CGFloat {
            UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
                .sizeThatFits(in: CGSize(width: CGFloat(390), height: CGFloat.greatestFiniteMagnitude))
                .height
        }

        let fixed = Text("Home").font(.system(size: 16, weight: .semibold))
        let scaled = Text("Home").scaledSystemFont(size: 16, weight: .semibold, relativeTo: .headline)

        XCTAssertEqual(height(scaled, .large), height(fixed, .large), accuracy: 0.5,
                       "At the default text size the approved design must be unchanged")
        XCTAssertGreaterThan(height(scaled, .accessibility3), height(fixed, .accessibility3) * 1.3,
                             "Text must grow with Dynamic Type where fixed sizes do not")
    }

    func testChatComposerGeometryUsesOnlyCanonicalPillAndMultilineRadii() {
        XCTAssertFalse(
            ChatComposerGeometry.isMultiline(
                textHeight: ChatComposerGeometry.multilineTextHeightThreshold
            )
        )
        XCTAssertTrue(
            ChatComposerGeometry.isMultiline(
                textHeight: ChatComposerGeometry.multilineTextHeightThreshold + 1
            )
        )
        // A Dynamic Type-scaled threshold keeps one line of large text in the single-line layout.
        let scaledThreshold = ChatComposerGeometry.multilineTextHeightThreshold * 2
        XCTAssertFalse(
            ChatComposerGeometry.isMultiline(
                textHeight: ChatComposerGeometry.multilineTextHeightThreshold + 1,
                threshold: scaledThreshold
            )
        )
        XCTAssertEqual(
            ChatComposerGeometry.cornerRadius(isMultiline: false),
            JovieTokens.controlHeight
        )
        XCTAssertEqual(
            ChatComposerGeometry.cornerRadius(isMultiline: true),
            JovieTokens.controlRadius
        )
    }

    func testChatComposerGeometryDisablesTransitionAnimationForReducedMotion() {
        XCTAssertNil(ChatComposerGeometry.transitionAnimation(reduceMotion: true))
        XCTAssertNotNil(ChatComposerGeometry.transitionAnimation(reduceMotion: false))
        XCTAssertNil(ChatComposerGeometry.morphAnimation(reduceMotion: true))
        XCTAssertNotNil(ChatComposerGeometry.morphAnimation(reduceMotion: false))
    }

    @MainActor
    func testComposerLoggingPrototypeIsDefaultOffAndKeepsStableModeOrder() {
        XCTAssertFalse(
            ComposerLoggingPrototypePolicy.isEnabled(arguments: [], isGateEnabled: { _ in false })
        )
        XCTAssertFalse(
            ComposerLoggingPrototypePolicy.isEnabled(arguments: [], isGateEnabled: { key in
                key == ComposerLoggingPrototypePolicy.gateKey
            })
        )
        XCTAssertEqual(ComposerLoggingMode.allCases, [.weight, .bodyFat, .photo])
        XCTAssertEqual(ComposerLoggingMode.allCases.map(\.title), ["Weight", "Body fat", "Photo"])
        XCTAssertTrue(ComposerLoggingPrototypePolicy.allowsHoldDrag(isAccessibilitySize: false))
        XCTAssertFalse(
            ComposerLoggingPrototypePolicy.allowsHoldDrag(isAccessibilitySize: true),
            "The expanded accessibility fallback remains tap-first so options cannot move under a held finger"
        )
    }

    func testComposerLoggingTapSelectionRequiresOneOptionActivation() {
        var selector = LoggingSelectorPrototypeState()

        selector.toggleTapSelection()
        selector.toggleTapSelection()
        XCTAssertEqual(selector.phase, .composer, "Fast repeated plus taps may close but never select or send")

        selector.toggleTapSelection()
        XCTAssertTrue(selector.isPresented)
        XCTAssertEqual(selector.phase, .tapSelection)
        XCTAssertEqual(selector.selectFromTap(.bodyFat), .bodyFat)
        XCTAssertFalse(selector.isPresented)
        XCTAssertNil(selector.highlightedMode)
        XCTAssertNil(selector.selectFromTap(.weight), "A repeated callback cannot route a second mode")
    }

    func testComposerLoggingDragSelectionTracksTargetsAndReleaseOnlyReturnsInputType() {
        var selector = LoggingSelectorPrototypeState()

        selector.beginDragSelection()
        XCTAssertTrue(selector.updateDragSelection(over: .weight))
        XCTAssertFalse(selector.updateDragSelection(over: .weight), "A stationary finger must not repeat haptics")
        XCTAssertTrue(selector.updateDragSelection(over: .photo))
        XCTAssertEqual(selector.highlightedMode, .photo)
        XCTAssertEqual(selector.finishDragSelection(over: .photo), .photo)
        XCTAssertFalse(selector.isPresented)
        XCTAssertNil(selector.highlightedMode)
    }

    func testComposerLoggingDragCancellationAndInterruptionRestoreComposer() {
        var selector = LoggingSelectorPrototypeState()

        selector.beginDragSelection()
        XCTAssertTrue(selector.updateDragSelection(over: .bodyFat))
        XCTAssertNil(selector.finishDragSelection(over: nil), "Releasing outside a target must cancel")
        XCTAssertEqual(selector.phase, .composer)

        selector.beginDragSelection()
        selector.cancel()
        XCTAssertEqual(selector.phase, .composer)
        XCTAssertNil(selector.highlightedMode)
    }

    func testHomeChatChromePinsComposerAndDropsPeerChatTab() {
        XCTAssertTrue(HomeChatChromePolicy.pinsComposerOnHome)
        XCTAssertFalse(HomeChatChromePolicy.showsTabBarOnHome)
        XCTAssertFalse(HomeChatChromePolicy.showsChatAsPeerNavigation)
        XCTAssertFalse(HomeChatChromePolicy.showsTopSegmentedTabs)
        XCTAssertTrue(HomeChatChromePolicy.usesJovieSwipeStructure)
        XCTAssertTrue(HomeChatChromePolicy.shouldExpandChat(afterSendingUserMessage: true))
        XCTAssertFalse(HomeChatChromePolicy.shouldExpandChat(afterSendingUserMessage: false))
        XCTAssertTrue(HomeChatChromePolicy.shouldShowComposer(isChatExpanded: false, isOnStats: false))
        XCTAssertFalse(HomeChatChromePolicy.shouldShowComposer(isChatExpanded: false, isOnStats: true))
        XCTAssertTrue(HomeChatChromePolicy.shouldShowComposer(isChatExpanded: true, isOnStats: true))
        XCTAssertEqual(
            HomeChatChromePolicy.worldClassScreen(isChatExpanded: false, selected: .photoTimeline),
            .photoTimeline
        )
        XCTAssertEqual(
            HomeChatChromePolicy.worldClassScreen(isChatExpanded: true, selected: .photoTimeline),
            .chat
        )
        XCTAssertEqual(
            HomeChatChromePolicy.worldClassScreen(isChatExpanded: false, selected: .stats),
            .stats
        )
    }

    func testHomeSwipeMatchesFounderIAContract() {
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: 80,
                translationY: 10,
                startX: 20,
                isOnStats: false,
                isChatExpanded: false
            ),
            .stats
        )
        for (hasMenu, expected) in [(true, HomeSwipeDestination.menu), (false, .none)] {
            XCTAssertEqual(HomeChatChromePolicy.swipeDestination(
                translationX: -90, translationY: 8, startX: 180, isOnStats: false, isChatExpanded: false, hasMenu: hasMenu
            ), expected, "A left swipe opens the menu only where there is one; Home v2 has none (LYB-433)")
        }
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: -90,
                translationY: 8,
                startX: 180,
                isOnStats: true,
                isChatExpanded: false
            ),
            .home
        )
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: 90,
                translationY: 8,
                startX: 180,
                isOnStats: false,
                isChatExpanded: true
            ),
            .collapseChat
        )
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: 40,
                translationY: 8,
                startX: 20,
                isOnStats: false,
                isChatExpanded: false
            ),
            .none
        )
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: -90,
                translationY: 120,
                startX: 180,
                isOnStats: false,
                isChatExpanded: false
            ),
            .none
        )
    }

    func testAskOverProgressCollapsesBeforeNavigatingItsUnderlyingPage() {
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: 90,
                translationY: 8,
                startX: 180,
                isOnStats: true,
                isChatExpanded: true
            ),
            .collapseChat
        )
        XCTAssertEqual(
            HomeChatChromePolicy.swipeDestination(
                translationX: 90,
                translationY: 8,
                startX: 20,
                isOnStats: true,
                isChatExpanded: true
            ),
            .collapseChat,
            "Ask must collapse to its owning workspace before navigation changes"
        )
    }

    func testJovieSessionPolicyRequiresNonEmptyAccessToken() {
        XCTAssertFalse(JovieSessionPolicy.isSignedIn(nil))
        XCTAssertFalse(
            JovieSessionPolicy.isSignedIn(
                .localFixture(subject: "user", email: "user@example.com", accessToken: "")
            )
        )
        XCTAssertFalse(
            JovieSessionPolicy.isSignedIn(
                .localFixture(subject: "user", email: "user@example.com", accessToken: "   ")
            )
        )
        XCTAssertTrue(
            JovieSessionPolicy.isSignedIn(
                .localFixture(subject: "user", email: "user@example.com")
            )
        )
    }

    func testIncompleteOnboardingRequiresBodyCompositionOnboarding() {
        XCTAssertTrue(
            LaunchSurfacePolicy.requiresBodyCompositionOnboarding(
                hasCompletedOnboarding: false
            )
        )
        XCTAssertFalse(
            LaunchSurfacePolicy.requiresBodyCompositionOnboarding(
                hasCompletedOnboarding: true
            )
        )
    }

    func testIncompleteProfileRequiresProfileCompletion() {
        XCTAssertTrue(
            LaunchSurfacePolicy.requiresCompleteProfile(
                isProfileComplete: false
            )
        )
        XCTAssertFalse(
            LaunchSurfacePolicy.requiresCompleteProfile(
                isProfileComplete: true
            )
        )
    }

    func testEntryDeepLinkPolicyRequiresFullLaunchGateChain() {
        let user = makeLaunchPolicyUser(id: "eligible-user")

        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: false,
                user: user,
                hasCompletedOnboarding: true,
                isSubscribed: true
            )
        )
        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: nil,
                hasCompletedOnboarding: true,
                isSubscribed: true
            )
        )
        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: user,
                hasCompletedOnboarding: false,
                isSubscribed: true
            )
        )
        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: makeLaunchPolicyUser(id: "incomplete-user", height: 0),
                hasCompletedOnboarding: true,
                isSubscribed: true
            )
        )
        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: user,
                hasCompletedOnboarding: true,
                isSubscribed: false
            )
        )
        XCTAssertTrue(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: user,
                hasCompletedOnboarding: true,
                isSubscribed: true
            )
        )
    }

    func testEntryDeepLinkParserSupportsCustomSchemeTabs() throws {
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "logyourbody://log/weight"))),
            .entry(tab: 0)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "logyourbody://log/bodyfat"))),
            .entry(tab: 1)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "logyourbody://log/photo"))),
            .entry(tab: 2)
        )
    }

    func testEntryDeepLinkParserSupportsUniversalLinks() throws {
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://logyourbody.com/log/weight"))),
            .entry(tab: 0)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://www.logyourbody.com/log/bodyfat"))),
            .entry(tab: 1)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://www.logyourbody.com/log/photo"))),
            .entry(tab: 2)
        )
    }

    func testEntryDeepLinkParserDefaultsGenericLogLinksToWeightTab() throws {
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "logyourbody://log"))),
            .entry(tab: 0)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://www.logyourbody.com/log"))),
            .entry(tab: 0)
        )
        XCTAssertEqual(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://www.logyourbody.com/log/unknown"))),
            .entry(tab: 0)
        )
    }

    func testEntryDeepLinkParserIgnoresUnsupportedUrlsAndKeepsOAuthCallbacksSeparate() throws {
        var insecureUniversalLink = URLComponents()
        insecureUniversalLink.scheme = "http"
        insecureUniversalLink.host = "logyourbody.com"
        insecureUniversalLink.path = "/log/weight"

        XCTAssertNil(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "https://example.com/log/weight")))
        )
        XCTAssertNil(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(insecureUniversalLink.url))
        )
        XCTAssertNil(
            LogYourBodyDeepLink.destination(for: try XCTUnwrap(URL(string: "logyourbody://settings")))
        )

        let oauthURL = try XCTUnwrap(URL(string: "logyourbody://oauth-callback"))
        XCTAssertTrue(LogYourBodyDeepLink.isOAuthCallback(oauthURL))
        XCTAssertNil(LogYourBodyDeepLink.destination(for: oauthURL))
    }

    func testEntryDeepLinkRoutingStoresDuringStartupAndReplaysWhenEligible() {
        let destination = LogYourBodyDeepLink.Destination.entry(tab: 2)
        let receivedAt = Date()
        let pending = EntryDeepLinkRoutingPolicy.PendingDestination(
            destination: destination,
            userId: nil,
            receivedAt: receivedAt
        )

        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.action(
                for: destination,
                canOpenNow: false,
                canStoreForLater: true
            ),
            .store(destination)
        )
        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.actionForStoredDestination(
                pending,
                currentUserId: "restored-user",
                canOpenNow: true,
                canStoreForLater: true,
                now: receivedAt.addingTimeInterval(1)
            ),
            .open(destination)
        )
    }

    func testEntryDeepLinkRoutingDropsKnownSignedOutUsers() {
        let destination = LogYourBodyDeepLink.Destination.entry(tab: 0)
        let receivedAt = Date()
        let pending = EntryDeepLinkRoutingPolicy.PendingDestination(
            destination: destination,
            userId: nil,
            receivedAt: receivedAt
        )

        XCTAssertFalse(
            EntryDeepLinkRoutingPolicy.canStoreForLater(
                isAuthProviderLoaded: true,
                isAuthenticated: false
            )
        )
        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.action(
                for: destination,
                canOpenNow: false,
                canStoreForLater: false
            ),
            .ignore
        )
        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.actionForStoredDestination(
                pending,
                currentUserId: nil,
                canOpenNow: false,
                canStoreForLater: false,
                now: receivedAt.addingTimeInterval(1)
            ),
            .ignore
        )
    }

    func testEntryDeepLinkRoutingKeepsAuthenticatedDeferredLinksUntilDownstreamGatesOpen() {
        let destination = LogYourBodyDeepLink.Destination.entry(tab: 1)
        let receivedAt = Date()
        let pending = EntryDeepLinkRoutingPolicy.PendingDestination(
            destination: destination,
            userId: "user-a",
            receivedAt: receivedAt
        )

        XCTAssertTrue(
            EntryDeepLinkRoutingPolicy.canStoreForLater(
                isAuthProviderLoaded: true,
                isAuthenticated: true
            )
        )
        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.actionForStoredDestination(
                pending,
                currentUserId: "user-a",
                canOpenNow: false,
                canStoreForLater: true,
                now: receivedAt.addingTimeInterval(1)
            ),
            .keepPending
        )
    }

    func testEntryDeepLinkRoutingExpiresStalePendingLinks() {
        let receivedAt = Date()
        let pending = EntryDeepLinkRoutingPolicy.PendingDestination(
            destination: .entry(tab: 2),
            userId: "user-a",
            receivedAt: receivedAt
        )

        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.actionForStoredDestination(
                pending,
                currentUserId: "user-a",
                canOpenNow: true,
                canStoreForLater: true,
                now: receivedAt.addingTimeInterval(EntryDeepLinkRoutingPolicy.pendingLinkTTL + 1)
            ),
            .ignore
        )
    }

    func testEntryDeepLinkRoutingClearsPendingLinksAcrossAccountSwitch() {
        let receivedAt = Date()
        let pending = EntryDeepLinkRoutingPolicy.PendingDestination(
            destination: .entry(tab: 1),
            userId: "user-a",
            receivedAt: receivedAt
        )

        XCTAssertEqual(
            EntryDeepLinkRoutingPolicy.actionForStoredDestination(
                pending,
                currentUserId: "user-b",
                canOpenNow: true,
                canStoreForLater: true,
                now: receivedAt.addingTimeInterval(1)
            ),
            .ignore
        )
    }

    @MainActor
    func testEntryDeepLinkPolicyBlocksAccountSwitchWithPreviousOnboardingCompletion() {
        let suiteName = "entry-deeplink-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = OnboardingStateManager(defaults: defaults, currentVersion: 1)
        manager.markCompleted(userId: "previous-user")

        let newUser = makeLaunchPolicyUser(id: "new-user")

        XCTAssertFalse(manager.hasCompletedCurrentVersion(for: newUser.id))
        XCTAssertFalse(
            EntryDeepLinkPolicy.canOpenEntrySheet(
                isAuthenticated: true,
                user: newUser,
                hasCompletedOnboarding: manager.hasCompletedCurrentVersion(for: newUser.id),
                isSubscribed: true
            )
        )
    }

    func testProfileCompletionPolicyRequiresRealNameHeightAndDateOfBirth() {
        let dateOfBirth = Date(timeIntervalSince1970: 631_152_000)
        let completeProfile = UserProfile(
            id: "profile-complete",
            email: "complete@example.com",
            username: nil,
            fullName: "Complete User",
            dateOfBirth: dateOfBirth,
            height: 180,
            heightUnit: "cm",
            gender: "male",
            activityLevel: nil,
            goalWeight: nil,
            goalWeightUnit: nil,
            onboardingCompleted: true
        )
        let blankNameProfile = UserProfile(
            id: "profile-blank-name",
            email: "blank@example.com",
            username: nil,
            fullName: "   ",
            dateOfBirth: dateOfBirth,
            height: 180,
            heightUnit: "cm",
            gender: "male",
            activityLevel: nil,
            goalWeight: nil,
            goalWeightUnit: nil,
            onboardingCompleted: true
        )
        let skippedChartProfile = UserProfile(
            id: "profile-skipped-chart",
            email: "chart@example.com",
            username: nil,
            fullName: "Chart User",
            dateOfBirth: dateOfBirth,
            height: 180,
            heightUnit: "cm",
            gender: nil,
            activityLevel: nil,
            goalWeight: nil,
            goalWeightUnit: nil,
            onboardingCompleted: true
        )
        let zeroHeightProfile = UserProfile(
            id: "profile-zero-height",
            email: "height@example.com",
            username: nil,
            fullName: "Height User",
            dateOfBirth: dateOfBirth,
            height: 0,
            heightUnit: "cm",
            gender: "male",
            activityLevel: nil,
            goalWeight: nil,
            goalWeightUnit: nil,
            onboardingCompleted: true
        )

        XCTAssertTrue(ProfileCompletionPolicy.isComplete(profile: completeProfile, fallbackName: nil))
        XCTAssertFalse(ProfileCompletionPolicy.isComplete(profile: blankNameProfile, fallbackName: nil))
        XCTAssertFalse(ProfileCompletionPolicy.isComplete(profile: zeroHeightProfile, fallbackName: nil))
        XCTAssertTrue(ProfileCompletionPolicy.isComplete(profile: blankNameProfile, fallbackName: "Fallback User"))
        XCTAssertTrue(
            ProfileCompletionPolicy.isComplete(profile: skippedChartProfile, fallbackName: nil),
            "Skipping the male or female chart must not bring setup back"
        )
    }

    func testWorldClassScreenCatalogCoversAllFortySixApprovedStates() {
        XCTAssertEqual(WorldClassScreen.allCases.count, 46)

        let counts = Dictionary(grouping: WorldClassScreen.allCases, by: \.flow)
            .mapValues(\.count)

        XCTAssertEqual(counts[.entry], 5)
        XCTAssertEqual(counts[.onboarding], 17)
        XCTAssertEqual(counts[.core], 11)
        XCTAssertEqual(counts[.subscription], 3)
        XCTAssertEqual(counts[.account], 10)
    }

    func testWorldClassScreenIdentifiersAreStableUniqueAccessibilityAnchors() {
        let identifiers = WorldClassScreen.allCases.map(\.accessibilityIdentifier)

        XCTAssertEqual(Set(identifiers).count, WorldClassScreen.allCases.count)
        XCTAssertTrue(identifiers.allSatisfy { $0.hasPrefix("world_class_screen_") })
        XCTAssertTrue(identifiers.allSatisfy { !$0.contains(" ") })
    }

    func testWorldClassSharedControlTokensStayAtLeastFortyFourPoints() {
        XCTAssertGreaterThanOrEqual(JovieTokens.minimumHitTarget, 44)
        XCTAssertGreaterThanOrEqual(JovieTokens.compactControlHeight, JovieTokens.minimumHitTarget)
        XCTAssertGreaterThanOrEqual(JovieTokens.controlHeight, JovieTokens.minimumHitTarget)
    }

    private func makeLaunchPolicyUser(
        id: String,
        name: String = "Launch User",
        height: Double = 180
    ) -> User {
        User(
            id: id,
            email: "\(id)@example.com",
            name: name,
            avatarUrl: nil,
            profile: UserProfile(
                id: "profile-\(id)",
                email: "\(id)@example.com",
                username: nil,
                fullName: name,
                dateOfBirth: Date(timeIntervalSince1970: 631_152_000),
                height: height,
                heightUnit: "cm",
                gender: "male",
                activityLevel: nil,
                goalWeight: nil,
                goalWeightUnit: nil,
                onboardingCompleted: true
            ),
            onboardingCompleted: true
        )
    }
}
