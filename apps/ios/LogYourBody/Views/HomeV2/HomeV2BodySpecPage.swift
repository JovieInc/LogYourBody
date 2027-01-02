//
// HomeV2BodySpecPage.swift
// LogYourBody
//
import SwiftUI

/// BodySpec: connect it, see when it was last checked, and what it brought.
struct HomeV2BodySpecPage: View {
    @Bindable var store: ScansStore
    @State private var isPicking = false
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem

    private var isConnected: Bool { store.state.isConnected }

    var body: some View {
        HomeV2YouPage(title: ScansCopy.bodySpec, placement: isConnected ? .top : .center) {
            if isConnected {
                connected
            } else {
                SetupQuestion(title: ScansCopy.offTitle, detail: ScansCopy.offDetail, top: 0)
                    .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
            }
        } footer: {
            if isConnected {
                disconnect
            } else {
                offFooter
            }
        }
        .sheet(item: $store.problem) { drawer($0) }
        .scanPDFPicker(isPresented: $isPicking) { Task { await store.load() } }
    }

    private func addPDF() { isPicking = true }

    private var connected: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeV2YouDetailRow(title: ScansCopy.bodySpec, detail: store.status, systemImage: "viewfinder") {
                if store.check == .looking {
                    ProgressView()
                        .tint(HomeV2Tokens.Colors.secondary)
                        .frame(minWidth: JovieTokens.minimumHitTarget)
                        .accessibilityHidden(true)
                } else {
                    HomeV2SmallButton(
                        title: store.needsAnotherTry ? HomeV2YouPageCopy.tryAgain : ScansCopy.checkNow,
                        style: store.needsAnotherTry ? .primary : .quiet, identifier: "body_spec_check"
                    ) { Task { await store.lookForScans() } }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("body_spec_status")
            VStack(spacing: 0) {
                ForEach(store.bodySpecScans) {
                    ScanRow(scan: $0, system: MeasurementSystem.fromStored(rawValue: measurementSystem))
                }
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
        .padding(.top, HomeV2Tokens.Space.tight)
    }

    private var disconnect: some View {
        HStack {
            if store.check != .looking {
                HomeV2SmallButton(
                    title: ScansCopy.disconnect, style: .quiet, identifier: "body_spec_disconnect", action: store.disconnect
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, HomeV2Tokens.MainAction.trailing)
        .padding(.bottom, CheckInLayout.actionBottom)
    }

    @ViewBuilder private var offFooter: some View {
        if store.state.isConnecting {
            HomeV2YouFooter(main: connectAction(title: ScansCopy.connecting), isBusy: true)
        } else {
            SetupActionBar(
                quiet: SetupAction(title: ScansCopy.addPDF, identifier: "body_spec_add_pdf", action: addPDF),
                main: connectAction(title: ScansCopy.connect)
            )
        }
    }

    private func connectAction(title: String) -> SetupAction {
        SetupAction(title: title, identifier: "body_spec_connect") { Task { await store.connect() } }
    }

    @ViewBuilder private func drawer(_ problem: ScansStore.Problem) -> some View {
        switch problem {
        case .didNotConnect:
            SetupDrawer(
                title: ScansCopy.connectFailedTitle, detail: ScansCopy.connectFailedDetail,
                main: SetupAction(title: HomeV2YouPageCopy.tryAgain, identifier: "body_spec_connect_again") {
                    store.problem = nil
                    Task { await store.connect() }
                },
                quiet: SetupAction(title: ScansCopy.addPDF, identifier: "body_spec_failed_add_pdf") {
                    store.problem = nil
                    addPDF()
                }
            )
        case .stillConnected:
            SetupDrawer(
                title: ScansCopy.stillConnectedTitle, detail: ScansCopy.stillConnectedDetail,
                main: SetupAction(title: HomeV2YouPageCopy.tryAgain, identifier: "body_spec_disconnect_again") {
                    store.problem = nil
                    store.disconnect()
                },
                quiet: SetupAction(title: ScansCopy.notNow, identifier: "body_spec_disconnect_not_now") { store.problem = nil }
            )
        }
    }
}
