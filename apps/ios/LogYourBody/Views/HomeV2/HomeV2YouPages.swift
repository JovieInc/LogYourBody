//
// HomeV2YouPages.swift
// LogYourBody
//
import SwiftUI

/// Pages the You page pushes in its own navigation stack.
enum HomeV2YouRoute: Hashable {
    case name
    case height
    case goals
    case actionButton
    case plan
    case connections
    case importPhotos
    case scanHistory
    case export
    case sessions
    case help
    case legal
    case legalDocument(LegalDocumentView.LegalDocumentType)
    case deleteAccount
}

struct HomeV2YouDestination: View {
    let route: HomeV2YouRoute
    var onGoalsChanged: () -> Void = {}

    var body: some View {
        switch route {
        case .name, .height:
            // Your page opens these itself, since it saves what they return.
            EmptyView()
        case .goals:
            HomeV2YouGoalsPage(onGoalsChanged: onGoalsChanged)
        case .actionButton:
            HomeV2ActionButtonPage()
        case .plan:
            HomeV2YouPlanPage()
        case .connections:
            HomeV2ConnectionsPage()
        case .importPhotos:
            BulkPhotoImportView()
                .environmentObject(AuthManager.shared)
        case .scanHistory:
            if Constants.isBodySpecEnabled {
                BodySpecIntegrationView()
                    .environmentObject(AuthManager.shared)
            } else {
                HomeV2ConnectionsPage()
            }
        case .export:
            ExportDataView()
                .environmentObject(AuthManager.shared)
        case .sessions:
            SecuritySessionsView()
        case .help:
            BugReportPromptSheet(leave: .back)
                .environmentObject(BugReportManager.shared)
        case .legal:
            HomeV2YouLegalPage()
        case .legalDocument(let type):
            LegalDocumentView(documentType: type)
        case .deleteAccount:
            DeleteAccountView()
                .environmentObject(AuthManager.shared)
        }
    }
}

/// Terms and privacy: both documents on one small page.
struct HomeV2YouLegalPage: View {
    private let documents: [LegalDocumentView.LegalDocumentType] = [.privacy, .terms]

    var body: some View {
        HomeV2YouPage(title: HomeV2YouRow.legal.title) {
            VStack(spacing: 0) {
                ForEach(documents, id: \.self) { document in
                    NavigationLink(value: HomeV2YouRoute.legalDocument(document)) {
                        HomeV2YouRowContent(title: document.pageTitle, showsChevron: true) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(document.title)
                }
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
    }
}
