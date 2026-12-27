import SwiftUI

struct BodyScoreHealthConnectView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel

    var body: some View {
        if viewModel.isRequestingHealthImport {
            SetupReadingScreen(
                title: SetupCopy.readingHealth,
                picture: .bench,
                progress: viewModel.progress(for: .healthConnect),
                onBack: viewModel.goBack,
                screen: .appleHealth
            )
        } else {
            connect
        }
    }

    private var connect: some View {
        SetupScreen(
            progress: viewModel.progress(for: .healthConnect),
            onBack: viewModel.goBack,
            screen: .appleHealth,
            contentAlignment: .bottom
        ) {
            SetupBackdrop(picture: .bench)
        } content: {
            SetupHeadline(title: SetupCopy.connectTitle, detail: SetupCopy.connectDetail)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, SetupLayout.headlineBottom)
        } footer: {
            SetupActionBar(
                quiet: SetupAction(
                    title: SetupCopy.typeInstead, identifier: "body_score_onboarding_enter_manually_button",
                    action: viewModel.skipHealthKit
                ),
                main: SetupAction(
                    title: SetupCopy.connect, identifier: "body_score_onboarding_connect_health_button",
                    action: viewModel.startHealthKitImport
                )
            )
        }
    }
}

#Preview {
    BodyScoreHealthConnectView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
