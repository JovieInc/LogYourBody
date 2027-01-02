//
// MainTabView.swift
// LogYourBody
//
import SwiftUI
import UIKit

struct MainTabView: View {
    @AppStorage(Constants.healthKitSyncEnabledKey) private var healthKitSyncEnabled = true
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var realtimeSyncManager: RealtimeSyncManager
    @Binding private var releaseReviewDestination: ReleaseReviewDestination?

    init(releaseReviewDestination: Binding<ReleaseReviewDestination?> = .constant(nil)) {
        _releaseReviewDestination = releaseReviewDestination
    }

    var body: some View {
        NavigationStack {
            switch PaidAppSurfacePolicy.surface() {
            case .photoTimelineHUD:
                DashboardViewLiquid(
                    layoutMode: .photoTimelineHUD,
                    releaseReviewDestination: $releaseReviewDestination
                )
            }
        }
        .onAppear {
            bootstrapHealthSync()
        }
    }

    private func bootstrapHealthSync() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-lybUITestPhotoTimelineHUDFixture") {
            return
        }
        #endif

        HealthSyncCoordinator.shared.bootstrapIfNeeded(syncEnabled: healthKitSyncEnabled)
    }
}

#Preview {
    NavigationStack {
        MainTabView()
            .environmentObject(AuthManager())
            .environmentObject(RealtimeSyncManager.shared)
    }
}

private struct FailedChatTurn: Equatable {
    let message: String
    let clientMessageId: String
}

@MainActor
struct ChatTabView: View {
    @Binding var chatSession: AccountSessionChatDraft.Values
    var showsTranscript: Bool = true
    var onExpandRequest: () -> Void = {}
    var loggingPrototypeEnabled = false
    var onLoggingModeSelected: (ComposerLoggingMode) -> Void = { _ in }
    /// Home v2 (LYB-433): a typed number logs as on Today, the keyboard comes
    /// up when Today's composer opened Ask, and search narrows earlier questions.
    var askLogging: HomeV2AskLogging?
    var focusesComposerOnAppear = false
    var isSearchingEarlier: Binding<Bool> = .constant(false)

    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Approved sizes at the default text setting; they scale only with the user's Dynamic Type choice.
    @ScaledMetric(relativeTo: .footnote) private var starterPromptFontSize: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var composerFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var composerMultilineThreshold: CGFloat =
        ChatComposerGeometry.multilineTextHeightThreshold
    @State private var composerTextHeight: CGFloat = 0
    @State private var loggingSelector = LoggingSelectorPrototypeState()
    @State private var loggingTargetFrames: [ComposerLoggingMode: CGRect] = [:]
    @State private var didRecognizeLoggingHold = false
    @State private var isRoutingLoggingMode = false
    @State private var loggingRouteID: UUID?
    @State private var isResponding = false
    @State private var historyAccess: ChatHistoryAccess = .loading
    @State private var chatService = AppServicePorts.chatService
    /// UI-test-only trail of send and load events (LQ chat-root flake probe).
    @State private var sendProbe = ChatSendProbe()
    @State private var conversationLoadId: UUID?
    @State private var conversationOwner: AuthManager.ProfileSessionOwnership?
    @State private var messages: [ChatMessage] = []
    @State private var conversationId = UUID().uuidString
    @State private var currentRequestTask: Task<Void, Never>?
    @State private var activeClientMessageId: String?
    @State private var requestGeneration: UUID?
    @State private var failedTurn: FailedChatTurn?
    @State private var chatRecoveryPresentation = ChatRecoveryPresentation()
    @State private var deleteChat: HomeV2DeleteChat?
    @State private var trainingResponse: TrainingNextResponse?
    @State private var trainingPlanContext: TrainingPlanContext?
    @State private var trainingOwner: AuthManager.ProfileSessionOwnership?
    @State private var trainingLoadId: UUID?
    @State private var isTrainingLoading = false
    @State private var isStartingNextBlock = false
    @State private var trainingEnrollmentRequired = false
    @State private var trainingErrorMessage: String?
    @State private var trainingPresentation: TrainingPresentation?
    @State private var voiceCapture = VoiceCaptureService()
    @State private var voicePlayback = VoicePlaybackService()
    @State private var pendingVoiceSet: VoiceSetProposal?
    @State private var isVoiceSetConfirmationPresented = false
    @State private var pendingSpokenReply = PendingSpokenReply()
    @State private var askComposer = HomeV2TodayComposerModel()
    @State private var earlierQuery = ""
    @State private var foundQuestionID: String?
    @Namespace private var loggingHighlightNamespace
    private let trainingService: TrainingServicing = TrainingServiceRouting.service()
    @FocusState private var isComposerFocused: Bool
    @AccessibilityFocusState private var isLoggingPlusAccessibilityFocused: Bool

    private var chatErrorMessage: String? {
        get { chatRecoveryPresentation.message }
        nonmutating set { chatRecoveryPresentation.message = newValue }
    }

    private var isLoadingConversation: Bool { historyAccess == .loading }
    private var canStartTurn: Bool {
        guard historyAccess == .ready, !isResponding, let conversationOwner else { return false }
        return authManager.ownsAccountSession(conversationOwner)
    }
    private var draft: String {
        get { chatSession.draft }
        nonmutating set { chatSession.draft = newValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            accessibilityMarker(
                id: showsTranscript ? "chat_tab_root" : "home_chat_composer_dock",
                label: showsTranscript ? "Chat" : "Chat composer"
            )
            .accessibilityValue(sendProbe.accessibilityValue)
            // One or the other, so two fields never trade the keyboard back and forth.
            if isSearchPageUp { searchPage } else { chatSurface }
        }
        .background {
            if showsTranscript {
                (usesHomeV2Style ? HomeV2Tokens.Colors.canvas : theme.colors.background).ignoresSafeArea()
            }
        }
        .modifier(ChatTabWorldClassScreenModifier(isEnabled: showsTranscript))
        .task(id: authManager.captureAccountSession()) {
            await loadLatestConversation()
        }
        .task(id: authManager.captureAccountSession()) {
            trainingResponse = nil
            trainingPlanContext = nil
            trainingOwner = nil
            trainingPresentation = nil
            await loadTrainingNext()
        }
        .onReceive(NotificationCenter.default.publisher(for: .featureGatesDidChange)) { _ in
            Task { await loadTrainingNext() }
        }
        .task {
            askComposer.text = chatSession.draft
            guard focusesComposerOnAppear else { return }
            try? await Task.sleep(for: .milliseconds(150))
            isComposerFocused = true
        }
        .onChange(of: chatSession.draft) { _, text in
            askComposer.text = text
        }
        .onDisappear {
            conversationLoadId = nil
            currentRequestTask?.cancel()
            voiceCapture.cancel()
            loggingSelector.cancel()
            didRecognizeLoggingHold = false
            isRoutingLoggingMode = false
            loggingRouteID = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            cancelLoggingSelection(restoreAccessibilityFocus: false)
        }
        .onChange(of: loggingPrototypeEnabled) { _, isEnabled in
            if !isEnabled {
                cancelLoggingSelection(restoreAccessibilityFocus: false)
            }
        }
        .sheet(item: $deleteChat) { state in
            HomeV2DeleteChatDrawer(state: state, onDelete: {
                deleteChat = nil
                deleteCurrentConversation()
            }, onKeep: { deleteChat = nil })
        }
        .alert("Review voice set", isPresented: $isVoiceSetConfirmationPresented) {
            Button("Cancel", role: .cancel) { pendingVoiceSet = nil }
            Button("Log set") { confirmVoiceSet() }
        } message: {
            if let proposal = pendingVoiceSet {
                let load = proposal.loadKg.map { String(format: "%.1f kg", $0) } ?? "bodyweight"
                Text("Log \(proposal.reps) reps at \(load), \(proposal.rir) RIR for \(proposal.exerciseName), set \(proposal.setNumber)?")
            }
        }
        .fullScreenCover(item: $trainingPresentation) { presentation in
            switch presentation {
            case .setup:
                if delegatedTrainingEnabled, let ownership = authManager.captureAccountSession() {
                    delegatedTrainingView(ownership: ownership)
                } else {
                    TrainingEnrollmentView { sessionsPerWeek, equipment in
                        try await enrollTraining(sessionsPerWeek: sessionsPerWeek, equipment: equipment)
                    }
                }
            case .program(let ownership):
                delegatedTrainingView(ownership: ownership)
            case .session, .voiceSetReview:
                LaunchHiddenSurfaceRecovery { trainingPresentation = nil }
            case .cycleReview(let ownership):
                TrainingCycleReviewView(
                    isCurrent: { authManager.ownsAccountSession(ownership) },
                    accessToken: { await chatAccessToken() },
                    onApplied: { await loadTrainingNext() }
                )
            case .canvas:
                LaunchHiddenSurfaceRecovery { trainingPresentation = nil }
            }
        }
    }

    private var chatSurface: some View {
        VStack(spacing: 0) {
            if showsTranscript {
                chatMessages
            }
            starterPrompts
                .layoutPriority(dynamicTypeSize.isAccessibilitySize && chatErrorMessage != nil ? 1 : 0)
        }
        .frame(maxHeight: showsTranscript ? .infinity : nil)
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsTranscript, !usesHomeV2Style {
                chatHeader
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if trainingCardsEnabled, let session = trainingResponse?.session,
                   let ownership = trainingOwner, authManager.ownsAccountSession(ownership) {
                    Button {
                        openTrainingSession(session, ownership: ownership)
                    } label: {
                        Label("Workout · \(session.title)", systemImage: "figure.strengthtraining.traditional")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
                    }
                    .accessibilityHint("Open the saved session. Chat is not required to log sets.")
                    .accessibilityIdentifier("training_persistent_workout")
                    .background(theme.colors.surface)
                }
                if usesHomeV2Style {
                    homeV2Composer
                } else {
                    composer
                }
            }
        }
    }

    private var chatHeader: some View {
        HStack(spacing: 8) {
            Text("Private body chat")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.colors.textSecondary)

            if isLoadingConversation {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.colors.textSecondary)
                    .accessibilityLabel("Loading conversation")
            } else {
                Circle()
                    .fill(chatErrorMessage == nil ? theme.colors.accentTeal : Color.appWarning)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }

            Spacer(minLength: 0)

            if messages.contains(where: { $0.role == .user }) {
                Menu {
                    Button("Delete Chat", systemImage: "trash", role: .destructive) {
                        deleteChat = .ask
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.colors.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Chat options")
                .accessibilityIdentifier("chat_options_menu")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.colors.border.opacity(0.55))
                .frame(height: 1)
        }
    }

    /// The Ask surface (Pencil C4/C5) under the gate: the root header owns
    /// the title, replies read as prose, the proof line stays visible.
    private var usesHomeV2Style: Bool {
        HomeV2Policy.isEnabled()
    }

    private var chatMessages: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if showsTranscript && usesHomeV2Style {
                        homeV2AskTop(proxy: proxy)
                    } else if showsTranscript && trainingCoachEnabled {
                        trainingCard
                    }

                    if isLoadingConversation {
                        HomeV2AskLoading(showsQuestion: true)
                            .accessibilityLabel("Loading your conversation")
                            .accessibilityIdentifier("chat_loading_state")
                    }

                    ForEach(messages) { message in
                        if !message.text.isEmpty {
                            if usesHomeV2Style {
                                HomeV2AskMessage(message: message)
                                    .id(message.id)
                            } else {
                                ChatBubble(message: message)
                                    .id(message.id)
                            }
                        }
                    }

                    if usesHomeV2Style, showsTranscript, messages.contains(where: { $0.role == .user }) {
                        Button {
                            deleteChat = .ask
                        } label: {
                            Text(HomeV2AskCopy.deleteChat)
                                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                                .frame(minHeight: JovieTokens.minimumHitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home_v2_ask_delete")
                    }

                    if isResponding, messages.last?.text.isEmpty == true {
                        HomeV2AskLoading()
                            .accessibilityLabel("Waiting for the coach")
                            .accessibilityIdentifier("chat_thinking_indicator")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .task {
                // Back from search: the question that was picked, or the newest message.
                guard let id = foundQuestionID ?? messages.last?.id else { return }
                proxy.scrollTo(id, anchor: foundQuestionID == nil ? .bottom : .top)
                foundQuestionID = nil
            }
            .onChange(of: messages.count) { _, _ in
                guard let lastID = messages.last?.id else { return }
                withAnimation(.easeOut(duration: 0.24)) {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
            .onChange(of: isResponding) { _, responding in
                guard responding else { return }
                if let lastID = messages.last?.id {
                    withAnimation(.easeOut(duration: 0.24)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .accessibilityIdentifier("chat_messages")
    }

    private var starterPrompts: some View {
        VStack(spacing: 0) {
            if usesHomeV2Style, showsTranscript, messages.isEmpty, !dynamicTypeSize.isAccessibilitySize,
               chatErrorMessage == ChatServiceError.offline.errorDescription {
                HomeV2AskOffline()
            }
            // At the largest sizes the words scroll above the composer; otherwise they sit inside it.
            if let chatErrorMessage, !usesHomeV2Style || dynamicTypeSize.isAccessibilitySize {
                recoveryNotice(message: chatErrorMessage)
            }

            if historyAccess == .deleting || (!showsTranscript && isLoadingConversation) {
                ProgressView(historyAccess == .deleting ? "Deleting chat" : "Loading chat")
                    .font(.footnote)
                    .controlSize(.small)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("chat_loading_state")
            }

            if messages.isEmpty && !isComposerFocused && canStartTurn {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        starterPrompt("How am I doing?")
                        starterPrompt("Summarize my trend")
                        starterPrompt("What changed recently?")
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
                .transition(.opacity)
            }
        }
    }

    private func recoveryNotice(message: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    accessibleRecoveryMessage(message)
                    if recoveryNext != nil {
                        HStack {
                            Spacer(minLength: 0)
                            recoveryAction
                        }
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    recoveryMessage(message)
                    Spacer(minLength: 0)
                    recoveryAction
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.colors.surface.opacity(0.92))
        .accessibilityElement(children: .contain)
    }

    private func accessibleRecoveryMessage(_ message: String) -> some View {
        ChatRecoveryMessageLayout {
            recoveryMessage(message)
                .hidden()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            ScrollView(.vertical) {
                recoveryMessage(message)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.never)
            .accessibilityIdentifier("chat_recovery_message_scroll")
        }
    }

    private func recoveryMessage(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: chatRecoveryPresentation.kind == .pending ? "clock" : "exclamationmark.circle.fill")
                .foregroundStyle(
                    chatRecoveryPresentation.kind == .pending ? theme.colors.textSecondary : Color.appWarning
                )
                .accessibilityHidden(true)
            Text(message)
                .foregroundStyle(theme.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("chat_recovery_message")
        }
        .font(.subheadline.weight(.medium))
    }

    private var recoveryNext: HomeV2AskRecovery? {
        .next(hasFailedTurn: failedTurn != nil, access: historyAccess, presentation: chatRecoveryPresentation)
    }

    @ViewBuilder
    private var recoveryAction: some View {
        if let next = recoveryNext {
            HomeV2SmallButton(title: next.title, size: .inComposer, identifier: next.identifier) { recover(next) }
        }
    }

    private func recover(_ next: HomeV2AskRecovery) {
        switch next {
        case .retry:
            retryFailedTurn()
        case .reload, .checkAgain:
            Task { await loadLatestConversation() }
        case .signIn:
            // Refreshes the session when it can; otherwise the sign-in screen comes up by itself.
            Task {
                await authManager.handleProductAPIUnauthorized()
                await loadLatestConversation()
            }
        case .openSettings:
            chatErrorMessage = nil
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }

    private var trainingCoachEnabled: Bool {
        TrainingServiceRouting.isCoachEnabled { AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: $0) }
    }

    private var canvasEnabled: Bool {
        MesocycleCanvasPolicy.isEnabled { AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: $0) }
    }

    private var trainingCardsEnabled: Bool {
        TrainingNativeCardsPolicy.isEnabled { AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: $0) }
    }

    private var delegatedTrainingEnabled: Bool {
        trainingCoachEnabled && AppServicePorts.analyticsTracker.isFeatureEnabled(
            flagKey: DelegatedTrainingPolicy.featureGate
        )
    }

    private func delegatedTrainingView(ownership: AuthManager.ProfileSessionOwnership) -> some View {
        DelegatedTrainingView(
            initialProposal: trainingResponse?.nextBlock,
            cardsEnabled: trainingCardsEnabled,
            accessToken: { await chatAccessToken() },
            isCurrent: { authManager.ownsAccountSession(ownership) },
            onApplied: { await loadTrainingNext() }
        )
    }

    private func startNextTrainingBlock(
        _ proposal: TrainingPlanStoredProposal, ownership: AuthManager.ProfileSessionOwnership
    ) async {
        guard !isStartingNextBlock, authManager.ownsAccountSession(ownership) else { return }
        isStartingNextBlock = true
        defer { isStartingNextBlock = false }
        let model = DelegatedTrainingModel(
            service: URLSessionTrainingService(), initialProposal: proposal,
            accessToken: { await chatAccessToken() },
            isCurrent: { authManager.ownsAccountSession(ownership) }
        )
        if trainingCardsEnabled {
            _ = await model.decideCard(TrainingCardAction(reference: proposal.cardReference, name: .apply))
        } else {
            _ = await model.decide("apply")
        }
        await loadTrainingNext()
        if authManager.ownsAccountSession(ownership), let message = model.message {
            trainingErrorMessage = message
        }
    }

    private var voiceCoachEnabled: Bool {
        trainingCoachEnabled && VoiceCoachPolicy.isEnabled {
            AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: $0)
        }
    }

    @ViewBuilder
    private var trainingCard: some View {
        if isTrainingLoading && trainingResponse == nil && !trainingEnrollmentRequired {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Loading your next session")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.colors.textSecondary)
            }
            .padding(.horizontal, 4)
            .accessibilityIdentifier("training_loading_card")
        } else if trainingEnrollmentRequired {
            TrainingSetupCard { trainingPresentation = .setup }
        } else if let session = trainingResponse?.session, let ownership = trainingOwner,
                  authManager.ownsAccountSession(ownership) {
            if trainingCardsEnabled {
                ApprovedTrainingCard(reference: TrainingCardAdapter.workout(session)) {
                    trainingSessionCard(session, ownership: ownership)
                }
            } else { trainingSessionCard(session, ownership: ownership) }
        } else if let next = trainingResponse?.nextBlock, delegatedTrainingEnabled {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your next block is ready").font(.headline)
                if let transition = next.proposal.transition {
                    Text(transition.why)
                    Text("Staying: \(transition.staying.joined(separator: "; "))")
                    Text("Changing: \(transition.changing.joined(separator: "; "))")
                    if !transition.expiring.isEmpty {
                        Text("Expiring: \(transition.expiring.joined(separator: ", "))")
                    }
                }
                Button("Start next block") {
                    guard let ownership = authManager.captureAccountSession() else { return }
                    Task { await startNextTrainingBlock(next, ownership: ownership) }
                }
                .disabled(isStartingNextBlock || next.status != "proposed")
                .accessibilityIdentifier("training_start_next_block")
                Button("Review changes") {
                    guard let ownership = authManager.captureAccountSession() else { return }
                    trainingPresentation = .program(ownership)
                }
                if let trainingErrorMessage { Text(trainingErrorMessage).font(.footnote) }
            }
            .padding(16)
            .onAppear {
                BenefitEvents.homeDecisionShown(decisionId: next.proposal.id, decisionKind: "next_block")
            }
        } else if let week = trainingResponse?.week {
            if trainingResponse?.phase == "review" {
                Text("Block complete. Review your training before starting the next block.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.colors.text)
                    .accessibilityIdentifier("training_cycle_complete")
            } else {
                TrainingWeekCompleteCard(week: week)
            }
        } else if let trainingErrorMessage {
            Text(trainingErrorMessage)
                .font(.system(size: 13))
                .foregroundStyle(theme.colors.textSecondary)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.colors.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityIdentifier("training_error_card")
        }
        if trainingCoachEnabled {
            Button(trainingEnrollmentRequired ? "Review a training block" : "Review or repeat block") {
                guard let ownership = authManager.captureAccountSession() else { return }
                trainingPresentation = .cycleReview(ownership)
            }
            .buttonStyle(.plain)
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityIdentifier("training_review_cycle")
        }
        if trainingCardsEnabled && isTrainingLoading && trainingResponse?.session != nil {
            ProgressView("Refreshing saved session…").font(.footnote)
        }
        if trainingCardsEnabled, let message = trainingErrorMessage, trainingResponse?.session != nil {
            Text("Saved session available. \(message)").font(.footnote)
            Button("Refresh training") { Task { await loadTrainingNext() } }
                .frame(minHeight: JovieTokens.minimumHitTarget)
        }
        if trainingCardsEnabled, let plan = trainingPlanContext?.currentSetup?.delegated?.plan,
           let revisionId = trainingPlanContext?.currentSetup?.programRevisionId {
            MesoPlanCard(plan: plan, reference: TrainingCardReference(
                component: .mesoPlan, objectId: revisionId, revision: plan.revision
            )) { action in
                guard let ownership = trainingOwner, authManager.ownsAccountSession(ownership) else { return }
                do {
                    try TrainingCardAdapter.authorize(action, current: TrainingCardReference(
                        component: .mesoPlan, objectId: revisionId, revision: plan.revision
                    ), ownsSession: true, canWrite: false)
                    trainingPresentation = .program(ownership)
                } catch { trainingErrorMessage = "Refresh the saved plan to open it." }
            }
        } else if delegatedTrainingEnabled {
            Button("Review training plan") {
                guard let ownership = authManager.captureAccountSession() else { return }
                trainingPresentation = .program(ownership)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else if canvasEnabled {
            Button("Open week plan") {
                guard let ownership = authManager.captureAccountSession() else { return }
                trainingPresentation = .canvas(ownership)
            }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityIdentifier("training_open_canvas")
        }
    }

    private func trainingSessionCard(
        _ session: TrainingSession, ownership: AuthManager.ProfileSessionOwnership
    ) -> some View {
        TrainingCoachCard(
            session: session,
            onStart: { openTrainingSession(session, ownership: ownership) },
            onStop: { Task { await revokeTraining(ownership: ownership) } }
        )
    }

    private func openTrainingSession(_ session: TrainingSession, ownership: AuthManager.ProfileSessionOwnership) {
        guard authManager.ownsAccountSession(ownership) else { return }
        if trainingCardsEnabled {
            guard let current = trainingResponse?.session else { return }
            do {
                try TrainingCardAdapter.authorize(TrainingCardAction(
                    reference: TrainingCardAdapter.workout(session), name: .expand
                ), current: TrainingCardAdapter.workout(current), ownsSession: true, canWrite: false)
            } catch {
                trainingErrorMessage = "Refresh the saved session before opening it."
                return
            }
        }
        trainingPresentation = .session(session, ownership)
    }

    private func loadTrainingProgress(
        ownership: AuthManager.ProfileSessionOwnership
    ) async throws -> TrainingProgressResponse {
        var response: TrainingProgressResponse?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                response = try await trainingService.loadProgress(accessToken: accessToken)
            }
        )
        guard let response else { throw TrainingServiceError.invalidResponse }
        return response
    }

    private func reviewTrainingSelection(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingSelectionRequest
    ) async throws -> TrainingSelectionResponse {
        var response: TrainingSelectionResponse?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                response = try await URLSessionTrainingService().reviewSelection(accessToken: accessToken, request: request)
            }
        )
        guard let response else { throw TrainingServiceError.invalidResponse }
        return response
    }

    private func loadTrainingNext() async {
        let loadId = UUID()
        trainingLoadId = loadId
        guard showsTranscript || trainingCardsEnabled, trainingCoachEnabled,
              let ownership = authManager.captureAccountSession() else {
            isTrainingLoading = false
            trainingResponse = nil
            trainingPlanContext = nil
            trainingOwner = nil
            trainingEnrollmentRequired = false
            trainingErrorMessage = nil
            return
        }
        if trainingCardsEnabled, trainingResponse == nil {
            do {
                if let cached = try TrainingDraftStore.shared.activeSession(ownerId: ownership.subject) {
                    trainingResponse = TrainingNextResponse(
                        version: TrainingAPIContract.version, error: nil,
                        session: cached, week: cached.week, weekCount: nil, weeklyFractionalVolume: nil
                    )
                    trainingOwner = ownership
                }
            } catch {
                trainingErrorMessage = TrainingDraftError.unavailable.localizedDescription
            }
        }
        isTrainingLoading = true
        defer { if trainingLoadId == loadId { isTrainingLoading = false } }
        guard let accessToken = await chatAccessToken(),
              authManager.ownsAccountSession(ownership), trainingLoadId == loadId else {
            guard authManager.ownsAccountSession(ownership), trainingLoadId == loadId else { return }
            trainingErrorMessage = ChatServiceError.authenticationExpired.localizedDescription
            return
        }
        do {
            let response = try await trainingService.loadNext(accessToken: accessToken)
            guard response.version == TrainingAPIContract.version else { throw TrainingServiceError.invalidResponse }
            guard authManager.ownsAccountSession(ownership), trainingLoadId == loadId else { return }
            trainingResponse = response
            trainingOwner = ownership
            if trainingCardsEnabled {
                if let session = response.session {
                    try TrainingDraftStore.shared.cacheActiveSession(session, ownerId: ownership.subject)
                } else {
                    // Preserve continue/reopen when local logged or pending sets remain.
                    try TrainingDraftStore.shared.clearActiveSessionIfNoUnfinishedWork(
                        ownerId: ownership.subject
                    )
                }
            }
            trainingEnrollmentRequired = false
            trainingErrorMessage = nil
            if trainingCardsEnabled && delegatedTrainingEnabled {
                let context = try await URLSessionTrainingService().planningContext(accessToken: accessToken)
                guard authManager.ownsAccountSession(ownership), trainingLoadId == loadId else { return }
                trainingPlanContext = context
            }
        } catch let error as TrainingServiceError {
            guard authManager.ownsAccountSession(ownership), trainingLoadId == loadId else { return }
            if error == .server(code: "program_not_enrolled") {
                trainingResponse = nil
                trainingPlanContext = nil
                if trainingCardsEnabled { try? TrainingDraftStore.shared.clearActiveSession(ownerId: ownership.subject) }
                trainingEnrollmentRequired = true
                trainingErrorMessage = nil
            } else {
                trainingErrorMessage = error.localizedDescription
            }
        } catch {
            guard authManager.ownsAccountSession(ownership), trainingLoadId == loadId else { return }
            trainingErrorMessage = "Training is temporarily unavailable. Please try again."
        }
    }

    private func enrollTraining(sessionsPerWeek: Int, equipment: String) async throws {
        guard let accessToken = await chatAccessToken() else { throw TrainingServiceError.authenticationExpired }
        _ = try await trainingService.enroll(
            accessToken: accessToken,
            sessionsPerWeek: sessionsPerWeek,
            equipment: equipment
        )
        trainingEnrollmentRequired = false
        await loadTrainingNext()
    }

    private func logTrainingSet(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingSetLogRequest
    ) async throws -> TrainingSavedSet {
        var saved: TrainingSavedSet?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                saved = try await trainingService.logSet(accessToken: accessToken, request: request)
            }
        )
        guard let saved else { throw TrainingServiceError.invalidResponse }
        await loadTrainingNext()
        return saved
    }

    private func undoTrainingSet(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingSetUndoRequest
    ) async throws -> TrainingSavedSet {
        var undone: TrainingSavedSet?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                undone = try await trainingService.undoSet(accessToken: accessToken, request: request)
            }
        )
        guard let undone else { throw TrainingServiceError.invalidResponse }
        await loadTrainingNext()
        return undone
    }

    private func correctTrainingSet(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingSetCorrectionRequest
    ) async throws -> TrainingSavedSet {
        var corrected: TrainingSavedSet?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                corrected = try await trainingService.correctSet(accessToken: accessToken, request: request)
            }
        )
        guard let corrected else { throw TrainingServiceError.invalidResponse }
        await loadTrainingNext()
        return corrected
    }

    private func applyTrainingAction(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingWorkoutActionRequest
    ) async throws -> TrainingSession {
        var updated: TrainingSession?
        do {
            try await TrainingOwnedRequest.perform(
                isCurrent: { authManager.ownsAccountSession(ownership) },
                getToken: { await chatAccessToken() },
                send: { accessToken in
                    updated = try await trainingService.applyAction(accessToken: accessToken, request: request)
                }
            )
        } catch {
            let initialError = error
            let retryable = error is URLError || (error as? TrainingServiceError) == .invalidResponse
            if retryable {
                do {
                    try await TrainingOwnedRequest.perform(
                        isCurrent: { authManager.ownsAccountSession(ownership) },
                        getToken: { await chatAccessToken() },
                        send: { accessToken in
                            updated = try await trainingService.applyAction(
                                accessToken: accessToken,
                                request: request
                            )
                        }
                    )
                    if let updated {
                        if request.action.kind == "end" {
                            await loadTrainingNext()
                        } else {
                            replaceTrainingSession(updated)
                        }
                        return updated
                    }
                } catch {
                    // Fall through to authoritative reload using the same event id.
                }
            }
            // A response can be lost after the revisioned event commits. Reload
            // and acknowledge only that exact event id; never infer success from copy.
            await loadTrainingNext()
            if let recovered = trainingResponse?.session,
               recovered.id == request.sessionId,
               recovered.executionEvents?.contains(where: { $0.id == request.eventId }) == true {
                return recovered
            }
            throw initialError
        }
        guard let updated else { throw TrainingServiceError.invalidResponse }
        replaceTrainingSession(updated)
        if request.action.kind == "end" { await loadTrainingNext() }
        return updated
    }

    private func replaceTrainingSession(_ updated: TrainingSession) {
        if trainingCardsEnabled, let ownership = trainingOwner, authManager.ownsAccountSession(ownership) {
            do {
                try TrainingDraftStore.shared.updateCachedSession(updated, ownerId: ownership.subject)
            } catch {
                trainingErrorMessage = TrainingDraftError.unavailable.localizedDescription
            }
        }
        trainingResponse = trainingResponse.map {
            TrainingNextResponse(
                version: $0.version,
                error: $0.error,
                session: updated,
                week: $0.week,
                weekCount: $0.weekCount,
                weeklyFractionalVolume: $0.weeklyFractionalVolume,
                phase: $0.phase,
                decision: $0.decision,
                nextBlock: $0.nextBlock
            )
        }
    }

    private func parseTrainingVoice(
        ownership: AuthManager.ProfileSessionOwnership,
        session: TrainingSession,
        transcript: String,
        currentSet: VoiceSetContext?,
        lastCompletedSet: VoiceSetContext?
    ) async throws -> VoiceIntentResponse {
        guard authManager.ownsAccountSession(ownership), let token = await chatAccessToken(),
              authManager.ownsAccountSession(ownership)
        else { throw TrainingServiceError.authenticationExpired }
        let response = try await URLSessionVoiceService().parseIntent(
            transcript: transcript,
            accessToken: token,
            session: session,
            weightUnit: MeasurementSystem.preferredFromDefaults.weightUnit,
            currentSet: currentSet,
            lastCompletedSet: lastCompletedSet
        )
        guard authManager.ownsAccountSession(ownership) else {
            throw TrainingServiceError.authenticationExpired
        }
        return response
    }

    private func recordTrainingFeedback(
        ownership: AuthManager.ProfileSessionOwnership,
        request: TrainingFeedbackRequest
    ) async throws -> TrainingFeedbackResponse {
        var response: TrainingFeedbackResponse?
        try await TrainingOwnedRequest.perform(
            isCurrent: { authManager.ownsAccountSession(ownership) },
            getToken: { await chatAccessToken() },
            send: { accessToken in
                response = try await trainingService.recordFeedback(accessToken: accessToken, request: request)
            }
        )
        await loadTrainingNext()
        guard let response, authManager.ownsAccountSession(ownership) else {
            throw TrainingServiceError.authenticationExpired
        }
        return response
    }

    private func revokeTraining(ownership: AuthManager.ProfileSessionOwnership) async {
        do {
            try await TrainingOwnedRequest.perform(
                isCurrent: { authManager.ownsAccountSession(ownership) },
                getToken: { await chatAccessToken() },
                send: { accessToken in
                    let response = try await trainingService.revoke(accessToken: accessToken)
                    guard response.revoked else { throw TrainingServiceError.invalidResponse }
                }
            )
            try TrainingDraftStore.shared.purge(ownerId: ownership.subject)
            trainingResponse = nil
            trainingPlanContext = nil
            trainingOwner = nil
            trainingPresentation = nil
            trainingEnrollmentRequired = true
            trainingErrorMessage = nil
        } catch let error as LocalizedError {
            guard authManager.ownsAccountSession(ownership) else { return }
            trainingErrorMessage = error.errorDescription ?? "Training data could not be deleted."
        } catch {
            guard authManager.ownsAccountSession(ownership) else { return }
            trainingErrorMessage = "Training data could not be deleted."
        }
    }

    private func starterPrompt(_ text: String) -> some View {
        Button {
            send(text)
        } label: {
            Text(text)
                .font(.system(size: starterPromptFontSize, weight: .medium))
                .foregroundStyle(theme.colors.text)
                .padding(.horizontal, 12)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .background(theme.colors.surface, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(theme.colors.border, lineWidth: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var composer: some View {
        let isMultiline = ChatComposerGeometry.isMultiline(
            textHeight: composerTextHeight,
            threshold: composerMultilineThreshold
        )
        let cornerRadius = ChatComposerGeometry.cornerRadius(isMultiline: isMultiline)

        return ZStack(alignment: .bottom) {
            composerInputRow(isMultiline: isMultiline)
                .opacity(loggingSelector.isPresented ? 0 : 1)
                .allowsHitTesting(!loggingSelector.isPresented || loggingSelector.isDragging)
                .accessibilityHidden(loggingSelector.isPresented)

            if loggingSelector.isPresented {
                loggingModeSelector
                    .transition(.opacity)
            }
        }
        .padding(.leading, JovieTokens.compactInset)
        .padding(.trailing, JovieTokens.tightGap)
        .padding(.vertical, JovieTokens.tightGap)
        .dashboardChromeGlass(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            cornerRadius: cornerRadius,
            tint: isComposerFocused ? theme.colors.primary : .white,
            tintOpacity: isComposerFocused ? 0.16 : 0.1
        )
        .background { composerShellMarker }
        .padding(.horizontal, JovieTokens.screenInset)
        .padding(.vertical, JovieTokens.itemGap)
        .coordinateSpace(name: "composer_logging_selector")
        .onPreferenceChange(ChatComposerTextHeightPreferenceKey.self) { height in
            composerTextHeight = height
        }
        .onPreferenceChange(ComposerLoggingTargetFramePreferenceKey.self) { frames in
            loggingTargetFrames = frames
        }
        .onKeyPress(.escape) {
            guard loggingSelector.isPresented else { return .ignored }
            cancelLoggingSelection()
            return .handled
        }
        .accessibilityAction(.escape) {
            if loggingSelector.isPresented {
                cancelLoggingSelection()
            }
        }
        .animation(
            ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion),
            value: isMultiline
        )
        .animation(
            ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion),
            value: canSend
        )
        .animation(
            ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion),
            value: voiceCapture.isRecording
        )
        .animation(
            ChatComposerGeometry.morphAnimation(reduceMotion: reduceMotion),
            value: loggingSelector.isPresented
        )
        .animation(
            ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion),
            value: loggingSelector.highlightedMode
        )
    }

    private var homeV2Composer: some View {
        let isMultiline = ChatComposerGeometry.isMultiline(
            textHeight: composerTextHeight,
            threshold: composerMultilineThreshold
        )
        return VStack(alignment: .leading, spacing: 0) {
            if let askPrompt {
                HomeV2TodayComposerPrompt(
                    prompt: askPrompt, clash: nil, isBusy: askComposer.isSaving, onRetry: { send(draft) }
                )
            } else if let chatErrorMessage, !dynamicTypeSize.isAccessibilitySize {
                HomeV2ComposerPrompt(
                    text: chatErrorMessage, identifier: "chat_recovery_notice", textIdentifier: "chat_recovery_message"
                ) { recoveryAction }
            }
            if loggingSelector.isPresented {
                HomeV2LoggingMenu(
                    highlighted: loggingSelector.highlightedMode, frames: { ComposerLoggingTargetFrame(mode: $0) }
                ) { mode in
                    guard let selected = loggingSelector.selectFromTap(mode) else { return }
                    routeLoggingMode(selected)
                }
                .transition(.opacity)
            }
            if voiceCapture.isRecording || voiceCapture.isFinishing {
                HomeV2VoiceRow(
                    words: voiceCapture.transcriptPreview, level: voiceCapture.inputLevel,
                    isFinishing: voiceCapture.isFinishing, onStop: toggleVoiceCapture
                )
            } else {
                homeV2ComposerInputRow(isMultiline: isMultiline)
                    .background { composerShellMarker }
            }
        }
        .background(
            HomeV2Tokens.Colors.composer,
            in: RoundedRectangle(cornerRadius: HomeV2Tokens.Composer.radius, style: .continuous)
        )
        .padding(.horizontal, HomeV2Tokens.Composer.sideInset)
        .padding(.vertical, JovieTokens.itemGap)
        .coordinateSpace(name: "composer_logging_selector")
        .onPreferenceChange(ChatComposerTextHeightPreferenceKey.self) { height in
            composerTextHeight = height
        }
        .onPreferenceChange(ComposerLoggingTargetFramePreferenceKey.self) { frames in
            loggingTargetFrames = frames
        }
        .onKeyPress(.escape) {
            guard loggingSelector.isPresented else { return .ignored }
            cancelLoggingSelection()
            return .handled
        }
        .accessibilityAction(.escape) {
            if loggingSelector.isPresented {
                cancelLoggingSelection()
            }
        }
        .animation(ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion), value: isMultiline)
        .animation(ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion), value: canSend)
        .animation(ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion), value: voiceCapture.isRecording)
        .animation(ChatComposerGeometry.morphAnimation(reduceMotion: reduceMotion), value: loggingSelector.isPresented)
        .animation(ChatComposerGeometry.transitionAnimation(reduceMotion: reduceMotion), value: loggingSelector.highlightedMode)
    }

    private var composerShellMarker: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel("Chat composer container")
            .accessibilityIdentifier("chat_composer_shell")
    }

    private func homeV2ComposerInputRow(isMultiline: Bool) -> some View {
        HStack(alignment: isMultiline ? .bottom : .center, spacing: HomeV2Tokens.Space.tight) {
            loggingPlusButton
            homeV2ComposerField
            homeV2SendButton
            homeV2VoiceButton
        }
        .padding(.leading, HomeV2Tokens.Space.tight)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .frame(minHeight: HomeV2Tokens.Composer.height)
    }

    private var homeV2ComposerField: some View {
        let placeholder = HomeV2AskCopy.placeholder(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
        return ZStack(alignment: .topLeading) {
            if draft.isEmpty, !isComposerFocused {
                Text(placeholder)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            TextField(
                "",
                text: $chatSession.draft,
                prompt: Text(placeholder).foregroundStyle(.clear),
                axis: .vertical
            )
            .lineLimit(1...4)
            .focused($isComposerFocused)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .tint(HomeV2Tokens.Colors.ink)
            .submitLabel(.send)
            .onSubmit { send(draft) }
            .accessibilityLabel(placeholder)
            .accessibilityIdentifier("chat_composer")
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: ChatComposerTextHeightPreferenceKey.self,
                        value: geometry.size.height
                    )
                }
            }
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
    }

    private var homeV2SendButton: some View {
        let offersStop = isResponding
        let isActive = canSend || offersStop
        return Button {
            if offersStop {
                stopResponse()
            } else {
                send(draft)
            }
        } label: {
            Image(systemName: offersStop ? "stop.fill" : "arrow.up")
                .font(.system(size: offersStop ? 11 : 15, weight: .semibold))
                .foregroundStyle(isActive ? HomeV2Tokens.Colors.ctaInk : HomeV2Tokens.Colors.tertiary)
                .frame(width: HomeV2Tokens.Composer.buttonHeight, height: HomeV2Tokens.Composer.buttonHeight)
                .background(isActive ? HomeV2Tokens.Colors.ctaFill : HomeV2Tokens.Colors.floating, in: Circle())
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .disabled(!isActive)
        .buttonStyle(.plain)
        .accessibilityLabel(offersStop ? "Stop answer" : "Send message")
        .accessibilityIdentifier("chat_send_button")
    }

    private var homeV2VoiceButton: some View {
        Button(action: toggleVoiceCapture) {
            Image(systemName: "mic")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .disabled(!canStartTurn || voiceCapture.isFinishing)
        .buttonStyle(.plain)
        .accessibilityLabel(voiceCapture.isRecording ? "Stop Talk recording" : "Talk")
        .accessibilityIdentifier("chat_voice_button")
    }

    private func composerInputRow(isMultiline: Bool) -> some View {
        HStack(alignment: isMultiline ? .bottom : .center, spacing: JovieTokens.itemGap) {
            if loggingPrototypeEnabled {
                loggingPlusButton
            }

            TextField(
                usesHomeV2Style
                    ? HomeV2AskCopy.placeholder(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
                    : "Message LogYourBody",
                text: $chatSession.draft,
                axis: .vertical
            )
            .lineLimit(1...4)
            .focused($isComposerFocused)
            .font(.system(size: composerFontSize))
            .foregroundStyle(theme.colors.text)
            .tint(theme.colors.primary)
            .submitLabel(.send)
            .onSubmit {
                send(draft)
            }
            .accessibilityIdentifier("chat_composer")
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: ChatComposerTextHeightPreferenceKey.self,
                        value: geometry.size.height
                    )
                }
            }

            if loggingPrototypeEnabled, voiceCoachEnabled {
                voiceButton
            }

            sendButton

            if !loggingPrototypeEnabled, voiceCoachEnabled {
                voiceButton
            }
        }
    }

    /// The plus turns into the x that closes its menu.
    private var isMenuUp: Bool { usesHomeV2Style && loggingSelector.isPresented }

    private var loggingPlusButton: some View {
        Button {
            guard !isRoutingLoggingMode, loggingSelector.highlightedMode == nil else { return }
            // A slow press counts as a hold. Let go without choosing, and the menu stays up for a tap.
            if didRecognizeLoggingHold {
                didRecognizeLoggingHold = false
                return loggingSelector.keepOpenForTap()
            }
            isLoggingPlusAccessibilityFocused = false
            loggingSelector.toggleTapSelection()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .rotationEffect(.degrees(isMenuUp ? 45 : 0))
                .foregroundStyle(usesHomeV2Style ? HomeV2Tokens.Colors.secondary : theme.colors.text)
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(loggingHoldGesture)
        .accessibilityLabel(isMenuUp ? "Close logging options" : "Choose what to log")
        .accessibilityHint(isMenuUp ? "" : "Shows Weight, Body fat, and Photo. Touch and hold, then drag for a shortcut.")
        .accessibilityIdentifier(isMenuUp ? "composer_logging_close" : "composer_logging_plus")
        .accessibilityFocused($isLoggingPlusAccessibilityFocused)
    }

    private var sendButton: some View {
        let offersStop = isResponding
        return Button {
            if offersStop {
                stopResponse()
            } else {
                send(draft)
            }
        } label: {
            Image(systemName: isResponding ? "stop.fill" : "arrow.up")
                .font(.system(size: isResponding ? 11 : 15, weight: .bold))
                .foregroundStyle(
                    (canSend || isResponding) ? theme.colors.background : theme.colors.textTertiary
                )
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .background(
                    (canSend || isResponding) ? theme.colors.text : theme.colors.surface,
                    in: Circle()
                )
        }
        .disabled(!canSend && !isResponding)
        .buttonStyle(.plain)
        .accessibilityLabel(isResponding ? "Stop answer" : "Send message")
        .accessibilityIdentifier("chat_send_button")
    }

    private var voiceButton: some View {
        Button(action: toggleVoiceCapture) {
            Image(systemName: voiceCapture.isRecording ? "stop.fill" : "mic.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.colors.text)
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .background(theme.colors.surface, in: Circle())
        }
        .disabled(!canStartTurn || voiceCapture.isFinishing)
        .buttonStyle(.plain)
        .accessibilityLabel(voiceCapture.isRecording ? "Stop Talk recording" : "Talk")
        .accessibilityIdentifier("chat_voice_button")
    }

    @ViewBuilder
    private var loggingModeSelector: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                Button {
                    cancelLoggingSelection()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close logging options")
                .accessibilityIdentifier("composer_logging_close")

                ForEach(ComposerLoggingMode.allCases) { mode in
                    loggingModeButton(mode)
                }
            }
        } else {
            HStack(spacing: 0) {
                Button {
                    cancelLoggingSelection()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close logging options")
                .accessibilityIdentifier("composer_logging_close")

                ForEach(ComposerLoggingMode.allCases) { mode in
                    loggingModeButton(mode)
                }
            }
        }
    }

    private func loggingModeButton(_ mode: ComposerLoggingMode) -> some View {
        Button {
            guard let selected = loggingSelector.selectFromTap(mode) else { return }
            routeLoggingMode(selected)
        } label: {
            Text(mode.title)
                .font(.system(.subheadline, design: .default, weight: .medium))
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            if loggingSelector.highlightedMode == mode {
                RoundedRectangle(cornerRadius: JovieTokens.controlRadius, style: .continuous)
                    .fill(theme.colors.text.opacity(0.10))
                    .matchedGeometryEffect(id: "composer_logging_indicator", in: loggingHighlightNamespace)
            }
        }
        .modifier(ComposerLoggingTargetFrame(mode: mode))
        .accessibilityLabel("Log \(mode.title)")
        .accessibilityIdentifier(mode.accessibilityIdentifier)
    }

    private var loggingHoldGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.28, maximumDistance: 18)
            .sequenced(
                before: DragGesture(
                    minimumDistance: 0,
                    coordinateSpace: .named("composer_logging_selector")
                )
            )
            .onChanged { value in
                switch value {
                case .first(true):
                    beginLoggingHoldIfNeeded()
                case .second(true, let drag):
                    beginLoggingHoldIfNeeded()
                    updateLoggingHold(at: drag?.location)
                default:
                    break
                }
            }
            .onEnded { value in
                guard didRecognizeLoggingHold else { return }
                let mode: ComposerLoggingMode?
                if case .second(true, let drag) = value, let location = drag?.location {
                    mode = loggingMode(at: location)
                } else {
                    mode = nil
                }
                finishLoggingHold(over: mode)
            }
    }

    private func beginLoggingHoldIfNeeded() {
        guard ComposerLoggingPrototypePolicy.allowsHoldDrag(
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        ) else { return }
        guard !didRecognizeLoggingHold, !loggingSelector.isPresented else { return }
        didRecognizeLoggingHold = true
        loggingSelector.beginDragSelection()
    }

    private func updateLoggingHold(at location: CGPoint?) {
        let mode = location.flatMap(loggingMode(at:))
        if loggingSelector.updateDragSelection(over: mode), mode != nil {
            HapticManager.shared.selection()
        }
    }

    private func finishLoggingHold(over mode: ComposerLoggingMode?) {
        let selected = loggingSelector.finishDragSelection(over: mode)
        DispatchQueue.main.async {
            didRecognizeLoggingHold = false
        }
        if let selected {
            routeLoggingMode(selected)
        } else {
            isLoggingPlusAccessibilityFocused = true
        }
    }

    private func loggingMode(at location: CGPoint) -> ComposerLoggingMode? {
        ComposerLoggingMode.allCases.first { mode in
            loggingTargetFrames[mode]?.contains(location) == true
        }
    }

    private func routeLoggingMode(_ mode: ComposerLoggingMode) {
        guard !isRoutingLoggingMode else { return }
        isRoutingLoggingMode = true
        let routeID = UUID()
        loggingRouteID = routeID
        isComposerFocused = false

        Task { @MainActor in
            // Present on the next run-loop turn so this release cannot activate
            // a newly revealed Save or camera control.
            await Task.yield()
            guard loggingRouteID == routeID else { return }
            onLoggingModeSelected(mode)
            if loggingRouteID == routeID {
                loggingRouteID = nil
                isRoutingLoggingMode = false
            }
        }
    }

    private func cancelLoggingSelection(restoreAccessibilityFocus: Bool = true) {
        guard loggingSelector.isPresented || isRoutingLoggingMode || didRecognizeLoggingHold else { return }
        loggingSelector.cancel()
        didRecognizeLoggingHold = false
        isRoutingLoggingMode = false
        loggingRouteID = nil
        if restoreAccessibilityFocus {
            isLoggingPlusAccessibilityFocused = true
        }
    }

    private func accessibilityMarker(id: String, label: String) -> some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
            .allowsHitTesting(false)
    }

    private var canSend: Bool {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return canStartTurn || askOffer != nil
    }

    private var askOffer: HomeV2TodayPolicy.LogOffer? {
        guard usesHomeV2Style, let askLogging else { return nil }
        return HomeV2TodayPolicy.logOffer(for: draft, system: askLogging.system)
    }

    /// "Logs 181.0 lb for today", or Try again after a failed save.
    private var askPrompt: HomeV2TodayPrompt? {
        guard usesHomeV2Style, let askLogging else { return nil }
        let prompt = HomeV2TodayComposerPolicy.prompt(
            offer: askComposer.offer(system: askLogging.system), saveFailed: askComposer.saveFailed,
            logged: nil, hasClash: false, isHealthOff: false, asksForCheckIn: false
        )
        return prompt == .none ? nil : prompt
    }

    /// The next session when there is a program, then the person's earlier
    /// questions; a question scrolls to where it was asked.
    @ViewBuilder
    private func homeV2AskTop(proxy: ScrollViewProxy) -> some View {
        if trainingCoachEnabled, let session = trainingResponse?.session, let ownership = trainingOwner,
           authManager.ownsAccountSession(ownership) {
            HomeV2AskNextSession(
                title: session.title,
                detail: HomeV2AskCopy.sessionDetail(week: session.week, moves: session.exercises.count)
            ) {
                openTrainingSession(session, ownership: ownership)
            }
        } else if trainingCoachEnabled, trainingResponse != nil, !trainingEnrollmentRequired {
            trainingCard
        }
        let saved = HomeV2AskEarlierPolicy.questions(from: messages)
        if !saved.isEmpty {
            HomeV2AskEarlier(questions: saved) { question in
                withAnimation(.easeOut(duration: 0.24)) {
                    proxy.scrollTo(question.id, anchor: .top)
                }
            }
        }
    }

    private var isSearchPageUp: Bool { usesHomeV2Style && showsTranscript && isSearchingEarlier.wrappedValue }

    private var searchPage: some View {
        HomeV2AskSearch(
            questions: HomeV2AskEarlierPolicy.questions(from: messages, matching: earlierQuery),
            hasQuestions: messages.contains { $0.role == .user },
            query: $earlierQuery,
            onBack: closeSearch,
            onSelect: { question in
                closeSearch()
                foundQuestionID = question.id
            },
            onAsk: { words in
                closeSearch()
                draft = words
                Task { isComposerFocused = true }
            }
        )
    }

    private func closeSearch() {
        earlierQuery = ""
        isSearchingEarlier.wrappedValue = false
    }

    /// A plain number saves as a weight; it never becomes a chat turn.
    private func logAskNumberIfOffered(_ text: String) -> Bool {
        guard usesHomeV2Style, let askLogging else { return false }
        guard !askComposer.isSaving else { return true }
        askComposer.text = text
        guard case .save(let offer) = askComposer.route(system: askLogging.system) else { return false }
        let save = askLogging.save
        Task {
            if await askComposer.save(offer, using: save) { draft = askComposer.text }
        }
        return true
    }

    private func toggleVoiceCapture() {
        if voiceCapture.isRecording {
            Task { @MainActor in
                do {
                    let transcript = try await voiceCapture.finish()
                    await handleVoiceTranscript(transcript)
                } catch is CancellationError {
                    return
                } catch let error as LocalizedError {
                    chatErrorMessage = error.errorDescription ?? "Voice input is unavailable. Try again."
                } catch {
                    chatErrorMessage = "Voice input is unavailable. Try again."
                }
            }
            return
        }

        Task { @MainActor in
            chatErrorMessage = nil
            isComposerFocused = false
            do {
                try await voiceCapture.start()
            } catch let error as VoiceCaptureError {
                chatErrorMessage = error.askMessage
            } catch let error as LocalizedError {
                chatErrorMessage = error.errorDescription ?? "Voice input is unavailable. Try again."
            } catch {
                chatErrorMessage = "Voice input is unavailable. Try again."
            }
        }
    }

    private func handleVoiceTranscript(_ transcript: String) async {
        guard let accessToken = await chatAccessToken() else {
            chatErrorMessage = ChatServiceError.authenticationExpired.localizedDescription
            return
        }

        do {
            let intent = try await URLSessionVoiceService().parseIntent(
                transcript: transcript,
                accessToken: accessToken,
                session: trainingResponse?.session,
                weightUnit: MeasurementSystem.preferredFromDefaults.weightUnit
            )
            if intent.kind == "message" {
                send(transcript, shouldSpeakReply: true)
            } else if intent.kind == "log_set" {
                switch VoiceSetAdmission.route(
                    proposal: intent.proposal,
                    heard: intent.heard,
                    missingFields: intent.missingFields,
                    session: trainingResponse?.session
                ) {
                case .confirm(let proposal):
                    pendingVoiceSet = proposal
                    isVoiceSetConfirmationPresented = true
                case .review(let heard):
                    guard let session = trainingResponse?.session else {
                        draft = transcript
                        chatErrorMessage = VoiceSetAdmission.rejectedLogMessage
                        return
                    }
                    trainingPresentation = .voiceSetReview(session, heard)
                case .clarify(let fields, let rejected):
                    draft = transcript
                    chatErrorMessage = rejected
                        ? VoiceSetAdmission.rejectedLogMessage
                        : voiceClarification(for: fields)
                }
            } else {
                draft = transcript
                chatErrorMessage = voiceClarification(for: intent.missingFields ?? [])
            }
        } catch let error as LocalizedError {
            chatErrorMessage = error.errorDescription ?? "Voice is temporarily unavailable. Try again."
        } catch {
            chatErrorMessage = "Voice is temporarily unavailable. Try again."
        }
    }

    private func voiceClarification(for fields: [String]) -> String {
        let prompts: [String: String] = [
            "session": "start a training session",
            "exercise": "name one exercise in your current session",
            "set_number": "say the set number",
            "reps": "say the rep count",
            "rir": "say the reps in reserve",
            "weight": "say the load with a unit",
            "load_accounting": "say whether that load is per hand"
        ]
        let needed = fields.compactMap { prompts[$0] }
        if needed.isEmpty { return "Review the transcript before sending or logging it." }
        return "I heard a set log. To prepare it, \(needed.joined(separator: ", and ")). Nothing was logged."
    }

    private func confirmVoiceSet() {
        guard let proposal = pendingVoiceSet else { return }
        pendingVoiceSet = nil
        commitVoiceSet(proposal)
    }

    private func commitVoiceSet(_ proposal: VoiceSetProposal) {
        Task { @MainActor in
            guard let session = trainingResponse?.session,
                  let ownership = trainingOwner,
                  authManager.ownsAccountSession(ownership),
                  VoiceSetAdmission.admits(proposal, session: session),
                  let exercise = session.exercises.first(where: { $0.id == proposal.exerciseId })
            else {
                chatErrorMessage = VoiceSetAdmission.rejectedLogMessage
                return
            }
            let journal = TrainingSessionDraft(
                session: session,
                ownerId: ownership.subject,
                store: .shared,
                isCurrent: { authManager.ownsAccountSession(ownership) }
            )
            journal.update(exercise, setNumber: proposal.setNumber) {
                $0.repsText = String(proposal.reps)
                $0.loadText = TrainingLoadInputPolicy.savedText(for: proposal.loadKg)
                $0.rir = proposal.rir
            }
            await journal.saveAcknowledged(exercise, setNumber: proposal.setNumber) { request in
                try await logTrainingSet(ownership: ownership, request: request)
            }
            if journal.loggedSets["\(proposal.exerciseId)-\(proposal.setNumber)"] != nil {
                voicePlayback.speakOffline("Set logged.")
            } else {
                chatErrorMessage = journal.errorMessage ?? "The set could not be saved."
            }
        }
    }

    private func speakResponse(_ text: String, ownership: AuthManager.ProfileSessionOwnership) async {
        guard !text.isEmpty, authManager.ownsAccountSession(ownership) else { return }
        let accessToken = await chatAccessToken()
        guard authManager.ownsAccountSession(ownership) else { return }
        guard let accessToken else {
            voicePlayback.speakOffline(text)
            return
        }
        do {
            let audio = try await URLSessionVoiceService().speak(text: text, accessToken: accessToken)
            guard authManager.ownsAccountSession(ownership) else { return }
            try voicePlayback.play(audio)
        } catch {
            guard authManager.ownsAccountSession(ownership) else { return }
            voicePlayback.speakOffline(text)
        }
    }

    private func send(_ text: String, shouldSpeakReply: Bool = false) {
        if logAskNumberIfOffered(text) { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, canStartTurn else {
            sendProbe.record(
                trimmed.isEmpty ? "drop-empty" : isResponding ? "drop-responding" : "drop-loading"
            )
            return
        }
        guard trimmed.utf16.count <= ChatAPIContract.messageLimit else {
            chatErrorMessage = HomeV2AskCopy.tooLong
            return
        }
        sendProbe.record("send")

        let clientMessageId = UUID().uuidString
        pendingSpokenReply.track(
            clientMessageId: clientMessageId,
            shouldSpeakReply: shouldSpeakReply
        )
        messages.append(
            ChatMessage(
                role: .user,
                text: trimmed,
                clientMessageId: clientMessageId,
                delivery: .sending
            )
        )
        draft = ""
        isComposerFocused = false
        if HomeChatChromePolicy.shouldExpandChat(afterSendingUserMessage: true) {
            onExpandRequest()
        }
        startTurn(message: trimmed, clientMessageId: clientMessageId)
    }

    private func startTurn(message: String, clientMessageId: String) {
        guard let ownership = authManager.captureAccountSession() else {
            applyTurnFailure(.authenticationExpired, message: message, clientMessageId: clientMessageId)
            return
        }
        let turnConversationId = conversationId
        chatSession.interruptedTurn = ChatInterruptedTurn(
            conversationId: turnConversationId, clientMessageId: clientMessageId, message: message
        )
        let voiceMode = pendingSpokenReply.shouldSpeakReply(for: clientMessageId)
        currentRequestTask?.cancel()
        messages.removeAll { $0.replyToClientMessageId == clientMessageId }
        if let userIndex = messages.firstIndex(where: { $0.clientMessageId == clientMessageId }) {
            messages[userIndex].delivery = .sending
        }
        messages.append(
            ChatMessage(
                id: "stream-\(clientMessageId)",
                role: .assistant,
                text: "",
                replyToClientMessageId: clientMessageId,
                delivery: .sending
            )
        )

        failedTurn = nil
        chatErrorMessage = nil
        isResponding = true
        activeClientMessageId = clientMessageId
        let generation = UUID()
        requestGeneration = generation
        func isCurrent() -> Bool {
            requestGeneration == generation && authManager.ownsAccountSession(ownership)
        }
        AppServicePorts.analyticsTracker.track(event: "chat_first_message_sent")

        currentRequestTask = Task { @MainActor in
            defer {
                if requestGeneration == generation {
                    isResponding = false
                    activeClientMessageId = nil
                    requestGeneration = nil
                    currentRequestTask = nil
                }
            }

            do {
                try await ChatTurnExecutor.run(
                    accessToken: { await chatAccessToken() },
                    makeStream: { accessToken in
                        chatService.streamMessage(
                            accessToken: accessToken,
                            conversationId: turnConversationId,
                            clientMessageId: clientMessageId,
                            message: message,
                            voiceMode: voiceMode
                        )
                    },
                    isCurrent: isCurrent,
                    receive: { event in
                        switch event {
                        case .metadata(let serverConversationId, _, _):
                            conversationId = serverConversationId
                        case .delta(let text):
                            mutateAssistant(clientMessageId: clientMessageId) { assistant in
                                assistant.text += text
                            }
                        case .completed(let messageId, _, _):
                            chatSession.interruptedTurn = nil
                            mutateAssistant(clientMessageId: clientMessageId) { assistant in
                                assistant.id = messageId
                                assistant.delivery = .complete
                            }
                            if let userIndex = messages.firstIndex(where: { $0.clientMessageId == clientMessageId }) {
                                messages[userIndex].delivery = .complete
                            }
                            if let spokenResponse = messages.first(where: { $0.replyToClientMessageId == clientMessageId })?.text,
                               pendingSpokenReply.consumeIfMatching(clientMessageId: clientMessageId) {
                                Task { @MainActor in await speakResponse(spokenResponse, ownership: ownership) }
                            }
                        case .failure:
                            break
                        }
                    }
                )

                guard isCurrent() else { return }
                AppServicePorts.analyticsTracker.track(event: "chat_first_answer_completed")
            } catch is CancellationError {
                guard isCurrent(), !Task.isCancelled else { return }
                applyTurnFailure(.invalidResponse, message: message, clientMessageId: clientMessageId)
            } catch let error as ChatServiceError {
                guard isCurrent() else { return }
                applyTurnFailure(error, message: message, clientMessageId: clientMessageId)
            } catch {
                guard isCurrent() else { return }
                applyTurnFailure(
                    ChatServiceError.server(
                        message: "Chat is temporarily unavailable. Please try again.",
                        retryable: true
                    ),
                    message: message,
                    clientMessageId: clientMessageId
                )
            }
        }
    }

    private func retryFailedTurn() {
        guard let failedTurn, canStartTurn else { return }
        if HomeChatChromePolicy.shouldExpandChat(afterSendingUserMessage: true) {
            onExpandRequest()
        }
        startTurn(message: failedTurn.message, clientMessageId: failedTurn.clientMessageId)
    }

    private func stopResponse() {
        guard isResponding,
              let clientMessageId = activeClientMessageId,
              let userIndex = messages.firstIndex(where: { $0.clientMessageId == clientMessageId }) else {
            isResponding = false
            return
        }

        let failedMessage = messages[userIndex].text
        let task = currentRequestTask
        pendingSpokenReply.cancel(clientMessageId: clientMessageId)
        requestGeneration = nil
        currentRequestTask = nil
        task?.cancel()

        mutateAssistant(clientMessageId: clientMessageId) { assistant in
            assistant.delivery = .stopped
        }
        messages[userIndex].delivery = .stopped
        failedTurn = FailedChatTurn(message: failedMessage, clientMessageId: clientMessageId)
        chatErrorMessage = HomeV2AskCopy.stopped
        isResponding = false
        activeClientMessageId = nil
        AppServicePorts.analyticsTracker.track(event: "chat_first_answer_cancelled")
    }

    private func mutateAssistant(
        clientMessageId: String,
        mutation: (inout ChatMessage) -> Void
    ) {
        guard let index = messages.firstIndex(where: {
            $0.replyToClientMessageId == clientMessageId
        }) else { return }
        mutation(&messages[index])
    }

    private func applyTurnFailure(
        _ error: ChatServiceError,
        message: String,
        clientMessageId: String
    ) {
        messages.removeAll { $0.replyToClientMessageId == clientMessageId }
        if let userIndex = messages.firstIndex(where: { $0.clientMessageId == clientMessageId }) {
            messages[userIndex].delivery = .failed
        }
        if error != .authenticationExpired && error.isRetryable {
            failedTurn = FailedChatTurn(message: message, clientMessageId: clientMessageId)
        } else {
            failedTurn = nil
        }
        if error == .requestInProgress {
            failedTurn = nil
            historyAccess = .reloadRequired
        } else if error == .conversationChanged {
            chatSession.interruptedTurn = nil
            if draft.isEmpty { draft = message }
            historyAccess = .reloadRequired
        }
        chatErrorMessage = error.localizedDescription
        AppServicePorts.analyticsTracker.track(
            event: "chat_first_answer_failed",
            properties: ["retryable": error.isRetryable ? "true" : "false"]
        )
    }

    private func loadLatestConversation() async {
        let loadId = UUID()
        conversationLoadId = loadId
        sendProbe.record("load-start")
        defer { sendProbe.record(conversationLoadId == loadId ? "load-end" : "load-superseded") }
        let ownership = authManager.captureAccountSession()
        if conversationOwner != ownership {
            messages = []
            conversationId = UUID().uuidString
        }
        conversationOwner = ownership
        currentRequestTask?.cancel()
        currentRequestTask = nil
        requestGeneration = nil
        activeClientMessageId = nil
        isResponding = false
        historyAccess = .loading
        failedTurn = nil
        chatErrorMessage = nil

        guard let ownership else {
            chatErrorMessage = ChatServiceError.authenticationExpired.localizedDescription
            historyAccess = .unavailable
            return
        }
        func isCurrent() -> Bool {
            conversationLoadId == loadId && authManager.ownsAccountSession(ownership)
        }

        do {
            let conversation = try await ChatHistoryLoader.load(
                accessToken: { await chatAccessToken() },
                loadHistory: { try await chatService.loadLatest(accessToken: $0) },
                isCurrent: isCurrent
            )
            guard isCurrent() else { return }
            historyAccess = .ready
            guard let conversation else {
                messages = []
                conversationId = UUID().uuidString
                reconcileInterruptedTurn(with: nil)
                return
            }
            conversationId = conversation.id
            messages = conversation.messages.map { message in
                ChatMessage(
                    id: message.id,
                    role: message.role == .user ? .user : .assistant,
                    text: message.content,
                    clientMessageId: message.clientMessageId,
                    delivery: message.historyDelivery,
                    askedAt: message.askedAt
                )
            }
            let recovery = conversation.historyRecovery
            if let recovery, recovery.retryable {
                failedTurn = FailedChatTurn(message: recovery.message, clientMessageId: recovery.clientMessageId)
            }
            chatRecoveryPresentation.restore(recovery)
            if recovery?.shouldReload == true { historyAccess = .reloadRequired }
            reconcileInterruptedTurn(with: conversation)
        } catch is CancellationError {
            guard isCurrent(), !Task.isCancelled else { return }
            chatErrorMessage = HomeV2AskCopy.notLoaded
            historyAccess = .reloadRequired
        } catch let error as ChatServiceError {
            guard isCurrent() else { return }
            chatErrorMessage = error == .offline || error == .authenticationExpired
                ? error.localizedDescription : HomeV2AskCopy.notLoaded
            historyAccess = error == .authenticationExpired ? .unavailable : .reloadRequired
        } catch {
            guard isCurrent() else { return }
            chatErrorMessage = HomeV2AskCopy.notLoaded
            historyAccess = .reloadRequired
        }
    }

    private func reconcileInterruptedTurn(with history: ChatConversationSnapshot?) {
        guard let turn = chatSession.interruptedTurn else { return }
        switch turn.reconcile(with: history) {
        case .serverOwnsTurn:
            chatSession.interruptedTurn = nil
        case .anotherConversation:
            if draft.isEmpty {
                draft = turn.message
                chatSession.interruptedTurn = nil
            }
        case .retry:
            guard historyAccess == .ready else { return }
            conversationId = turn.conversationId
            messages.append(
                ChatMessage(role: .user, text: turn.message, clientMessageId: turn.clientMessageId, delivery: .failed)
            )
            failedTurn = FailedChatTurn(message: turn.message, clientMessageId: turn.clientMessageId)
            chatErrorMessage = HomeV2AskCopy.notSent
        }
    }

    private func deleteCurrentConversation() {
        guard canStartTurn, let ownership = authManager.captureAccountSession() else { return }
        let targetId = conversationId
        historyAccess = .deleting

        Task { @MainActor in
            @MainActor func isCurrent() -> Bool {
                authManager.ownsAccountSession(ownership) && historyAccess == .deleting && conversationId == targetId
            }
            defer { if isCurrent() { historyAccess = .ready } }
            let token = await chatAccessToken()
            guard isCurrent() else { return }
            guard let accessToken = token else {
                chatErrorMessage = ChatServiceError.authenticationExpired.localizedDescription
                historyAccess = .unavailable
                return
            }

            do {
                try await chatService.deleteConversation(
                    accessToken: accessToken,
                    conversationId: targetId
                )
                guard isCurrent() else { return }
                messages = []
                chatSession.interruptedTurn = nil
                conversationId = UUID().uuidString
                failedTurn = nil
                chatErrorMessage = nil
                historyAccess = .ready
                AppServicePorts.analyticsTracker.track(event: "chat_first_conversation_deleted")
            } catch let error as ChatServiceError {
                guard isCurrent() else { return }
                if error == .conversationChanged {
                    historyAccess = .reloadRequired
                    chatErrorMessage = error.localizedDescription
                } else {
                    deleteChat = .failed
                }
            } catch {
                guard isCurrent() else { return }
                deleteChat = .failed
            }
        }
    }

    private func chatAccessToken() async -> String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-lybUITestChatFirstFixture") {
            return "ui-test-bearer-token"
        }
        #endif
        return await authManager.getAccessToken()
    }
}

private struct ChatComposerTextHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ComposerLoggingTargetFramePreferenceKey: PreferenceKey {
    static var defaultValue: [ComposerLoggingMode: CGRect] = [:]

    static func reduce(
        value: inout [ComposerLoggingMode: CGRect],
        nextValue: () -> [ComposerLoggingMode: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

/// Where a choice sits, so a held finger can be matched to it.
private struct ComposerLoggingTargetFrame: ViewModifier {
    let mode: ComposerLoggingMode

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ComposerLoggingTargetFramePreferenceKey.self,
                    value: [mode: geometry.frame(in: .named("composer_logging_selector"))]
                )
            }
        }
    }
}

private struct ChatTabWorldClassScreenModifier: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.worldClassScreen(.chat)
        } else {
            content
        }
    }
}

/// A message on the Ask surface: the person's words in a quiet pill on the
/// right, the reply as plain prose with its proof line quieter below.
private struct HomeV2AskMessage: View {
    let message: ChatMessage

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 36)
                Text(message.text)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, HomeV2Tokens.Space.compact)
                    .padding(.vertical, HomeV2Tokens.Space.row)
                    .background(HomeV2Tokens.Colors.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .opacity(message.delivery == .failed ? 0.72 : 1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You: \(message.text)")
        } else {
            let reply = HomeV2AskReply.split(message.text)
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
                Text(reply.body)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let proof = reply.proof {
                    Text(proof)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("home_v2_ask_proof")
                }
                if message.delivery == .failed || message.delivery == .stopped {
                    Text(message.delivery == .stopped ? "Stopped" : "Not delivered")
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, weight: .medium, relativeTo: .caption)
                        .foregroundStyle(HomeV2Tokens.Colors.quiet)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("LogYourBody: \(message.text)")
        }
    }
}

private struct ChatBubble: View {
    @Environment(\.theme) private var theme
    let message: ChatMessage

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
            HStack {
                if message.role == .user {
                    Spacer(minLength: 36)
                }

                Text(message.text)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(message.role == .user ? theme.colors.background : theme.colors.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(
                        message.role == .user
                            ? theme.colors.text
                            : theme.colors.surface,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .overlay {
                        if message.role == .assistant {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(theme.colors.border, lineWidth: 1)
                        }
                    }
                    .opacity(message.delivery == .failed ? 0.72 : 1)

                if message.role == .assistant {
                    Spacer(minLength: 36)
                }
            }

            if message.delivery == .failed || message.delivery == .stopped {
                Text(message.delivery == .stopped ? "Stopped" : "Not delivered")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.colors.textTertiary)
                    .padding(.horizontal, 8)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            message.role == .user
                ? "You: \(message.text)"
                : "LogYourBody: \(message.text)"
        )
    }
}
