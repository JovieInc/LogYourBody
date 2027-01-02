//
// SecuritySessionsView.swift
// LogYourBody
//
import Observation
import SwiftUI

enum SessionListOrdering {
    /// Orders sessions for display: the current session pinned first, then most-recently-active first.
    static func sorted(_ sessions: [SessionInfo]) -> [SessionInfo] {
        sessions.sorted { session1, session2 in
            if session1.isCurrentSession != session2.isCurrentSession {
                return session1.isCurrentSession
            }
            return session1.lastActiveAt > session2.lastActiveAt
        }
    }
}

enum DevicesCopy {
    static let title = "Where you’re signed in"
    static let loading = "Finding your devices"
    static let alone = "Nowhere else"
    static let unlisted = "Other devices aren’t listed here yet"
    static let failed = "We couldn’t get the list"
    static let signOut = "Sign out"
    static let signOutDetail = "It’ll need your Apple Account to get back in."
    static let signOutFailed = "Check your connection, then try again."

    static func here(model: String) -> String { "This \(model)" }
    static func signedOut(_ name: String) -> String { "\(name) is signed out" }
    static func signOutTitle(_ name: String) -> String {
        name == SignedInDeviceName.unknown ? "Sign out the other device?" : "Sign out the \(name)?"
    }
    static func stillIn(_ name: String) -> String { "\(name) is still signed in" }

    static func lastUsed(_ date: Date, now: Date = Date()) -> String? {
        guard date > .distantPast else { return nil }
        let when = date.formatted(.relative(presentation: .named, unitsStyle: .wide))
        return now.timeIntervalSince(date) < 60 ? "Used just now" : "Last used \(when)"
    }
}

@MainActor
@Observable
final class DevicesStore {
    enum State {
        case loading
        case failed
        case loaded(SignedInDevices)
    }

    typealias Load = @MainActor () async throws -> SignedInDevices
    typealias SignOut = @MainActor (String) async throws -> Void

    private(set) var state: State
    private(set) var note: String?
    private(set) var isSigningOut = false
    var leaving: SessionInfo?
    var hasFailed = false
    private let load: Load
    private let signOut: SignOut

    init(
        state: State = .loading,
        load: @escaping Load = { try await AuthManager.shared.fetchSignedInDevices() },
        signOut: @escaping SignOut = { try await AuthManager.shared.signOutDevice(id: $0) }
    ) {
        self.state = state
        self.load = load
        self.signOut = signOut
    }

    func refresh() async {
        if case .failed = state { state = .loading }
        do {
            state = .loaded(try await load())
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }

    func ask(about session: SessionInfo) {
        hasFailed = false
        leaving = session
    }

    func signOutLeaving() async {
        guard let session = leaving, !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        do {
            try await signOut(session.id)
            if case .loaded(var devices) = state {
                devices.sessions.removeAll { $0.id == session.id }
                state = .loaded(devices)
            }
            note = DevicesCopy.signedOut(session.deviceName)
            leaving = nil
        } catch {
            hasFailed = true
        }
    }
}

/// Every device that is signed in, this one first.
struct SecuritySessionsView: View {
    @State private var store: DevicesStore

    init(store: DevicesStore? = nil) {
        _store = State(initialValue: store ?? DevicesStore())
    }

    var body: some View {
        Group {
            if case .failed = store.state {
                HomeV2YouPage(title: DevicesCopy.title, placement: .center) {
                    HomeV2YouProblem(title: DevicesCopy.failed, identifier: "sessions_try_again") {
                        Task { await store.refresh() }
                    }
                }
            } else {
                HomeV2YouPage(title: DevicesCopy.title) { list.padding(.top, HomeV2Tokens.Space.tight) }
            }
        }
        .worldClassScreen(.activeSessions)
        .task { await store.refresh() }
        .sheet(item: $store.leaving, content: drawer)
    }

    @ViewBuilder private var list: some View {
        if case .loaded(let devices) = store.state {
            ForEach(SessionListOrdering.sorted(devices.sessions)) { session in
                row(session)
            }
            if let note = store.note ?? note(for: devices) {
                Text(note)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.top, HomeV2Tokens.Space.row)
                    .accessibilityIdentifier("sessions_note")
            }
        } else {
            HomeV2YouBones(label: DevicesCopy.loading) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: HomeV2Tokens.Space.row) {
                        HomeV2YouBone(width: HomeV2Tokens.Space.margin, height: HomeV2Tokens.Space.margin)
                        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                            HomeV2YouBone(width: 128)
                            HomeV2YouBone(width: 178)
                        }
                    }
                    .frame(height: HomeV2YouLayout.detailRowHeight)
                }
            }
        }
    }

    private func note(for devices: SignedInDevices) -> String? {
        guard devices.isComplete else { return DevicesCopy.unlisted }
        return devices.sessions.count == 1 ? DevicesCopy.alone : nil
    }

    private func row(_ session: SessionInfo) -> some View {
        HomeV2YouDetailRow(
            title: session.deviceName,
            detail: session.isCurrentSession
                ? DevicesCopy.here(model: session.deviceType) : DevicesCopy.lastUsed(session.lastActiveAt),
            systemImage: SignedInDeviceName.symbol(for: session.deviceName)
        ) {
            if !session.isCurrentSession {
                HomeV2SmallButton(title: DevicesCopy.signOut, style: .quiet, identifier: "session_sign_out") {
                    store.ask(about: session)
                }
                .accessibilityLabel("\(DevicesCopy.signOut), \(session.deviceName)")
            }
        }
        .accessibilityElement(children: session.isCurrentSession ? .combine : .contain)
    }

    private func drawer(_ session: SessionInfo) -> some View {
        SetupDrawer(
            title: store.hasFailed ? DevicesCopy.stillIn(session.deviceName) : DevicesCopy.signOutTitle(session.deviceName),
            detail: store.hasFailed ? DevicesCopy.signOutFailed : DevicesCopy.signOutDetail,
            main: SetupAction(
                title: store.hasFailed ? HomeV2YouPageCopy.tryAgain : DevicesCopy.signOut,
                isEnabled: !store.isSigningOut, identifier: "session_sign_out_confirm"
            ) { Task { await store.signOutLeaving() } },
            quiet: SetupAction(title: HomeV2YouPageCopy.keepIt, identifier: "session_sign_out_cancel") { store.leaving = nil }
        )
    }
}
