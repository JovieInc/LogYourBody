import SwiftUI

struct BodyScoreLoadingView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel

    var body: some View {
        SetupReadingScreen(
            title: viewModel.scanImport == nil ? SetupCopy.workingItOut : SetupCopy.readingScan,
            picture: .formTall,
            progress: viewModel.progress(for: .bodyScore),
            screen: .calculation
        )
        .task {
            await viewModel.calculateScoreIfNeeded()
        }
    }
}

#Preview {
    BodyScoreLoadingView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
