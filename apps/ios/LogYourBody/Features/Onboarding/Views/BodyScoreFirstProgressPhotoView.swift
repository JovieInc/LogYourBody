import SwiftUI

enum OnboardingFirstPhotoAction: Equatable {
    case add
    case skip
}

struct OnboardingFirstPhotoActionState: Equatable {
    let isBusy: Bool
    let activeAction: OnboardingFirstPhotoAction?

    var disablesActions: Bool {
        isBusy || activeAction != nil
    }

    func showsLoader(for action: OnboardingFirstPhotoAction) -> Bool {
        activeAction == action
    }
}

/// What went wrong on the photo step, and what trying again does.
enum SetupPhotoFailure: String, Identifiable {
    /// The photo itself, after they closed the photo sheet on a failed save.
    case photo
    /// Today's entry, which the photo is attached to.
    case entry
    /// The end of setup, after the photo or "Not now".
    case finish

    var id: String { rawValue }
    var title: String { self == .photo ? SetupCopy.photoNotSaved : SetupCopy.notSaved }
    var canSkip: Bool { self != .finish }
}

struct BodyScoreFirstProgressPhotoView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel
    @EnvironmentObject private var authManager: AuthManager
    @State private var isAttachSheetPresented = false
    @State private var activeAction: OnboardingFirstPhotoAction?
    @State private var failure: SetupPhotoFailure?
    /// Held back until the photo sheet is gone, so two sheets never overlap.
    @State private var pendingFailure: SetupPhotoFailure?

    private var actionState: OnboardingFirstPhotoActionState {
        OnboardingFirstPhotoActionState(
            isBusy: viewModel.isPreparingFirstPhotoMetric || viewModel.isCompletingOnboarding,
            activeAction: activeAction
        )
    }

    var body: some View {
        SetupScreen(
            progress: viewModel.progress(for: .firstPhoto), onBack: viewModel.goBack, screen: .firstProgressPhoto
        ) {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                picture
                SetupQuestion(title: SetupCopy.photoTitle, detail: SetupCopy.keptPrivate, top: HomeV2Tokens.Space.margin)
            }
            .padding(.top, HomeV2Tokens.Space.row)
        } footer: {
            SetupActionBar(
                quiet: SetupAction(
                    title: SetupCopy.notNow, isEnabled: !actionState.disablesActions,
                    identifier: "onboarding_first_photo_skip_button"
                ) { Task { await finish(from: .skip) } },
                main: SetupAction(
                    title: SetupCopy.takePhoto, isEnabled: !actionState.disablesActions,
                    identifier: "onboarding_first_photo_add_button"
                ) { Task { await openPhotoSheet() } }
            )
        }
        .task {
            _ = await viewModel.prepareFirstPhotoBaselineMetric()
            if CaptureState.name == "photo-failed" { failure = .photo }
        }
        .sheet(isPresented: $isAttachSheetPresented, onDismiss: showPendingFailure) {
            ProgressPhotoAttachSheet(
                targetMetric: viewModel.onboardingFirstPhotoMetric,
                fallbackDate: Date(),
                onComplete: { await finish(from: .add) },
                onFailureChange: notePhotoFailure
            )
            .environmentObject(authManager)
        }
        .sheet(item: $failure) { failure in
            SetupDrawer(
                title: failure.title,
                detail: SetupCopy.checkConnection,
                main: SetupAction(title: SetupCopy.tryAgain, identifier: "setup_photo_retry_button") { retry(failure) },
                quiet: failure.canSkip ? skipAction : nil
            )
        }
    }

    private var picture: some View {
        Color.clear
            .containerRelativeFrame(.vertical) { length, _ in
                min(SetupLayout.photoHeight, length * SetupLayout.photoShare)
            }
            .overlay {
                Image("SetupFirstPhoto")
                    .resizable()
                    .scaledToFill()
            }
            .clipShape(RoundedRectangle(cornerRadius: SetupLayout.photoRadius, style: .continuous))
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .accessibilityHidden(true)
    }

    private var skipAction: SetupAction {
        SetupAction(title: SetupCopy.skipForNow, identifier: "setup_photo_skip_button") {
            failure = nil
            Task { await finish(from: .skip) }
        }
    }

    private func retry(_ kind: SetupPhotoFailure) {
        failure = nil
        Task {
            if kind == .finish {
                await finish(from: .skip)
            } else {
                await openPhotoSheet()
            }
        }
    }

    private func openPhotoSheet() async {
        activeAction = .add
        defer { activeAction = nil }
        guard await viewModel.prepareFirstPhotoBaselineMetric() != nil else {
            failure = .entry
            return
        }
        HapticManager.shared.selection()
        pendingFailure = nil
        isAttachSheetPresented = true
    }

    private func finish(from action: OnboardingFirstPhotoAction) async {
        activeAction = action
        defer { activeAction = nil }
        viewModel.firstPhotoErrorMessage = nil
        await viewModel.completeFirstPhotoStep()
        guard viewModel.firstPhotoErrorMessage != nil else { return }
        pendingFailure = .finish
        if !isAttachSheetPresented { showPendingFailure() }
    }

    /// Saving the photo and finishing setup are separate: a photo that saved
    /// doesn't clear a finish that failed.
    private func notePhotoFailure(_ hasFailed: Bool) {
        if hasFailed {
            pendingFailure = .photo
        } else if pendingFailure == .photo {
            pendingFailure = nil
        }
    }

    private func showPendingFailure() {
        failure = pendingFailure
        pendingFailure = nil
    }
}

#Preview {
    BodyScoreFirstProgressPhotoView(
        viewModel: OnboardingFlowViewModel(includesFirstPhotoStep: true)
    )
    .environmentObject(AuthManager.shared)
    .preferredColorScheme(.dark)
}
