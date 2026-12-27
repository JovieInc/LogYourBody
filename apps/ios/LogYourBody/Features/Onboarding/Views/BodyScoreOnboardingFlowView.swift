import SwiftUI

@MainActor
struct BodyScoreOnboardingFlowView: View {
    @StateObject private var viewModel: OnboardingFlowViewModel
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var subscriptionManager: SubscriptionManager
    @State private var hasTrackedOnboardingStart = false

    @MainActor
    init(viewModel: OnboardingFlowViewModel? = nil) {
        _viewModel = StateObject(wrappedValue: viewModel ?? OnboardingFlowViewModel())
    }

    var body: some View {
        Group {
            switch viewModel.currentStep {
            case .hook, .basics, .height:
                // The chart and the height moved to the profile; a draft parked on them starts over.
                BodyScoreHookView(viewModel: viewModel)
            case .healthConnect:
                BodyScoreHealthConnectView(viewModel: viewModel)
            case .healthConfirmation:
                BodyScoreHealthConfirmationView(viewModel: viewModel)
            case .manualWeight:
                BodyScoreManualWeightView(viewModel: viewModel)
            case .bodyFatChoice, .bodyFatNumeric, .bodyFatVisual:
                BodyScoreBodyFatNumericView(viewModel: viewModel)
            case .loading:
                BodyScoreLoadingView(viewModel: viewModel)
            case .bodyScore, .defaultHomeMode:
                BodyScoreRevealView(viewModel: viewModel)
            case .emailCapture, .account:
                BodyScoreEmailCaptureView(viewModel: viewModel)
            case .profileDetails:
                BodyScoreProfileDetailsView(viewModel: viewModel)
                    .environmentObject(authManager)
            case .firstPhoto:
                BodyScoreFirstProgressPhotoView(viewModel: viewModel)
                    .environmentObject(authManager)
            case .paywall:
                SubscriptionGateView()
                    .environmentObject(authManager)
                    .environmentObject(subscriptionManager)
            }
        }
        .environmentObject(authManager)
        .onAppear {
            switch CaptureState.name {
            case "health": viewModel.currentStep = .healthConnect
            case "health-reading":
                viewModel.currentStep = .healthConnect
                viewModel.isRequestingHealthImport = true
            case "health-found":
                viewModel.bodyScoreInput.healthSnapshot.weightKg = 82.6
                viewModel.bodyScoreInput.healthSnapshot.weightDate = Date()
                viewModel.bodyScoreInput.healthSnapshot.bodyFatPercentage = 18.4
                viewModel.bodyScoreInput.healthSnapshot.bodyFatDate = Date().addingTimeInterval(-86_400 * 9)
                viewModel.healthKitManager.latestStepCount = 8_412
                viewModel.currentStep = .healthConfirmation
            case "health-empty":
                viewModel.healthKitManager.latestStepCount = nil
                viewModel.currentStep = .healthConfirmation
            case "body-fat": viewModel.currentStep = .bodyFatNumeric
            case "weight": viewModel.currentStep = .manualWeight
            case "name", "chart", "not-saved": viewModel.currentStep = .profileDetails
            case "email": viewModel.currentStep = .emailCapture
            default: break
            }
            guard !hasTrackedOnboardingStart else { return }
            hasTrackedOnboardingStart = true
            AppServicePorts.analyticsTracker.track(
                event: "onboarding_started",
                properties: [
                    "entry_context": viewModel.entryContext.analyticsContext
                ]
            )
        }
    }
}

#Preview {
    BodyScoreOnboardingFlowView()
        .environmentObject(AuthManager.shared)
        .environmentObject(SubscriptionManager.shared)
}
