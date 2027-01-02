//
//  BiometricLockView.swift
//  LogYourBody
//
import SwiftUI

enum BiometricLockPolicy {
    static func shouldDisableForUITests(
        arguments: [String],
        environment: [String: String],
        userId: String?
    ) -> Bool {
        #if DEBUG
        let hasConfiguration = environment["XCTestConfigurationFilePath"]
            .map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        let hasUITestSession = UUID(uuidString: environment["XCTestSessionIdentifier"] ?? "") != nil &&
            (environment["XCTestBundlePath"]?.hasSuffix("/LogYourBodyUITests.xctest") ?? false)
        guard arguments.contains("-lybUITestDisableBiometricLock"),
              hasConfiguration || hasUITestSession,
              let userId else {
            return false
        }

        // Match the synthetic identities seeded by LogYourBodyApp. A normal
        // Debug launch must keep protecting the personal account on the device.
        let fixtures = [
            "-lybUITestPaidMVPFixture": "ui_test_paid_mvp_user_",
            "-lybUITestPaywallFixture": "ui_test_paywall_user_",
            "-lybUITestPaywallPlansFixture": "ui_test_paywall_user_",
            "-lybUITestPhotoTimelineHUDFixture": "ui_test_photo_hud_user_",
            "-lybUITestBodyScoreOnboardingFixture": "ui_test_onboarding_user_",
            "-lybUITestBodyScoreFirstPhotoFixture": "ui_test_onboarding_user_"
        ]
        return fixtures.contains { fixture, prefix in
            arguments.contains(fixture) && userId.hasPrefix(prefix) && userId.count > prefix.count
        }
        #else
        return false
        #endif
    }

    /// A new authentication attempt only starts while no attempt is in flight.
    static func canStartAuthentication(isAuthenticating: Bool) -> Bool {
        !isAuthenticating
    }

    /// A successful scan unlocks; biometrics being unavailable on the device
    /// must not lock the user out. An explicit failure keeps the lock.
    static func shouldUnlock(after result: BiometricAuthenticationResult) -> Bool {
        switch result {
        case .success, .unavailable:
            return true
        case .failure:
            return false
        }
    }

    /// The retry/passcode fallback is offered only after a completed failed
    /// attempt — never before the first attempt or while one is in flight.
    static func showsFallbackOptions(hasAttemptedOnce: Bool, isAuthenticating: Bool) -> Bool {
        hasAttemptedOnce && !isAuthenticating
    }

    /// Relock when the app reaches the background so the app-switcher snapshot
    /// and the next resume both show the lock instead of private content.
    /// `.inactive` is ignored so Control Center-style interruptions keep the
    /// current unlock state.
    static func shouldRelock(onEntering phase: ScenePhase, lockEnabled: Bool) -> Bool {
        lockEnabled && phase == .background
    }

    /// A shake instantly relocks while the lock is armed; otherwise the
    /// gesture is left for other handlers (shake-to-report).
    static func shouldLockOnShake(isLockArmed: Bool) -> Bool {
        isLockArmed
    }
}

enum BiometricLockCopy {
    static let locked = "Locked"
    static let failed = "That didn’t unlock"
    static let unlock = "Unlock"
    static let usePasscode = "Use passcode"
    static let reason = "Unlock LogYourBody"
}

/// Nothing private shows until iPhone knows who is holding it.
struct BiometricLockView: View {
    @Binding var isUnlocked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAuthenticating = false
    @State private var hasAttemptedOnce: Bool
    private let asksOnItsOwn: Bool
    private let authenticator: BiometricAuthenticating

    init(
        isUnlocked: Binding<Bool>, hasAttemptedOnce: Bool = false, asksOnItsOwn: Bool = true,
        authenticator: BiometricAuthenticating = LocalBiometricAuthenticationAdapter.shared
    ) {
        _isUnlocked = isUnlocked
        _hasAttemptedOnce = State(initialValue: hasAttemptedOnce)
        self.asksOnItsOwn = asksOnItsOwn
        self.authenticator = authenticator
    }

    private var didFail: Bool {
        BiometricLockPolicy.showsFallbackOptions(hasAttemptedOnce: hasAttemptedOnce, isAuthenticating: isAuthenticating)
    }

    var body: some View {
        SetupScreen(screen: .biometricLock, contentAlignment: .bottomLeading) {
            SetupBackdrop(picture: .formSide, fadesUnderWords: true)
        } content: {
            SetupHeadline(title: didFail ? BiometricLockCopy.failed : BiometricLockCopy.locked)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, SetupLayout.headlineBottom)
        } footer: {
            SetupActionBar(
                quiet: didFail
                    ? SetupAction(title: BiometricLockCopy.usePasscode, identifier: "biometric_lock_passcode") {
                        authenticate(withPasscode: true)
                    } : nil,
                main: SetupAction(
                    title: didFail ? SetupCopy.tryAgain : BiometricLockCopy.unlock, isEnabled: !isAuthenticating,
                    identifier: "biometric_lock_unlock"
                ) { authenticate() }
            )
        }
        .onAppear { if asksOnItsOwn { authenticate() } }
        .onChange(of: scenePhase) { _, newPhase in
            // An attempt fired while the app was still backgrounding fails
            // immediately; retry once the app is foregrounded again.
            if newPhase == .active, asksOnItsOwn { authenticate() }
        }
        .onDisappear { authenticator.cancelCurrentAuthentication() }
    }

    private func authenticate(withPasscode: Bool = false) {
        guard BiometricLockPolicy.canStartAuthentication(isAuthenticating: isAuthenticating) else { return }
        isAuthenticating = true
        Task {
            let result = withPasscode
                ? await authenticator.authenticateWithPasscode(reason: BiometricLockCopy.reason)
                : await authenticator.authenticate(
                    reason: BiometricLockCopy.reason, cancelTitle: nil, fallbackTitle: BiometricLockCopy.usePasscode,
                    timeout: 15, allowsDevicePasscode: true
                )
            isAuthenticating = false
            if BiometricLockPolicy.shouldUnlock(after: result) {
                unlock()
            } else {
                hasAttemptedOnce = true
            }
        }
    }

    private func unlock() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: JovieTokens.subtleDuration)) {
            isUnlocked = true
        }
    }
}

#Preview("Face ID") {
    BiometricLockView(isUnlocked: .constant(false))
        .preferredColorScheme(.dark)
}

#Preview("Unlocked") {
    BiometricLockView(isUnlocked: .constant(true))
        .preferredColorScheme(.dark)
}
