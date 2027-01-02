//
// LegalDocumentView.swift
// LogYourBody
//
import SwiftUI

// MARK: - Legal Document Loading

enum LegalDocumentLoader {
    static func loadMarkdown(
        for documentType: LegalDocumentView.LegalDocumentType,
        in bundle: Bundle = .main
    ) -> String? {
        // Try to load from Resources/Legal directory in bundle
        if let bundlePath = bundle.path(forResource: "Legal/\(documentType.filename)", ofType: "md"),
           let content = try? String(contentsOfFile: bundlePath, encoding: .utf8) {
            return content
        }

        // Try alternate path without subfolder
        if let bundlePath = bundle.path(forResource: documentType.filename, ofType: "md", inDirectory: "Legal"),
           let content = try? String(contentsOfFile: bundlePath, encoding: .utf8) {
            return content
        }

        // Try without any directory
        if let bundlePath = bundle.path(forResource: documentType.filename, ofType: "md"),
           let content = try? String(contentsOfFile: bundlePath, encoding: .utf8) {
            return content
        }

        return nil
    }
}

enum LegalDocumentCopy {
    static let loading = "Opening the page"
    static let failed = "This page didn’t load"
    static let failedDetail = "It’s also on our site."
    static let openSite = "Open the site"
}

/// One document in the app's own type: what it says never changes here.
struct LegalDocumentView: View {
    let documentType: LegalDocumentType
    var leave = LegalDocumentLeave.back
    /// Nil while it loads; `.some(nil)` when the app has no copy of it.
    @State private var content: String??
    @Environment(\.openURL) private var openURL

    init(documentType: LegalDocumentType, leave: LegalDocumentLeave = .back, content: String?? = nil) {
        self.documentType = documentType
        self.leave = leave
        _content = State(initialValue: content)
    }

    enum LegalDocumentType: CaseIterable {
        case terms
        case privacy
        case healthDisclosure
        case gdprCompliance
        case ccpaCompliance
        case openSourceLicenses

        var title: String {
            switch self {
            case .terms: return "Terms of Service"
            case .privacy: return "Privacy Policy"
            case .healthDisclosure: return "Health Disclosure"
            case .gdprCompliance: return "GDPR Compliance"
            case .ccpaCompliance: return "CCPA Compliance"
            case .openSourceLicenses: return "Open Source Licenses"
            }
        }

        var filename: String {
            switch self {
            case .terms: return "terms-of-service"
            case .privacy: return "privacy-policy"
            case .healthDisclosure: return "health-disclosure"
            case .gdprCompliance: return "gdpr-compliance"
            case .ccpaCompliance: return "ccpa-compliance"
            case .openSourceLicenses: return "open-source-licenses"
            }
        }

        /// The name on the page itself, short enough to sit between the buttons.
        var pageTitle: String {
            switch self {
            case .terms: return "Terms"
            case .privacy: return "Privacy"
            default: return title
            }
        }

        var siteURL: URL? {
            URL(string: "\(ProductRegistry.Hosts.marketing)/\(self == .terms ? "terms" : "privacy")")
        }
    }

    var body: some View {
        switch leave {
        case .back:
            page(.back, identifier: "home_v2_you_back")
        case .close(let identifier):
            page(.close, identifier: identifier)
        }
    }

    private func page(_ leave: HomeV2YouPageLeave, identifier: String) -> some View {
        HomeV2YouPage(
            title: documentType.pageTitle, leave: leave, leaveIdentifier: identifier,
            placement: content == .some(nil) ? .center : .top
        ) { words }
        .task {
            guard content == nil else { return }
            let type = documentType
            content = .some(await Task.detached { LegalDocumentLoader.loadMarkdown(for: type) }.value)
        }
    }

    @ViewBuilder private var words: some View {
        switch content {
        case .none:
            HomeV2YouBones(label: LegalDocumentCopy.loading) {
                HomeV2YouBone(width: 236, height: HomeV2Tokens.Space.margin)
                ForEach([338, 350, 322, 214], id: \.self) { HomeV2YouBone(width: $0) }
                HomeV2YouBone(width: 150, height: HomeV2Tokens.TypeSize.lead)
                    .padding(.top, HomeV2Tokens.Space.inset)
                ForEach([346, 330, 188], id: \.self) { HomeV2YouBone(width: $0) }
            }
            .padding(.top, HomeV2Tokens.Space.margin)
        case .some(.none):
            HomeV2YouProblem(
                title: LegalDocumentCopy.failed, detail: LegalDocumentCopy.failedDetail,
                button: LegalDocumentCopy.openSite, identifier: "legal_document_open_site"
            ) {
                if let url = documentType.siteURL { openURL(url) }
            }
        case .some(.some(let markdown)):
            MarkdownView(markdown: markdown)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.bottom, HomeV2Tokens.Space.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// How a document is left: back in a stack, or closed when it is a sheet.
enum LegalDocumentLeave: Equatable {
    case back
    case close(String)
}

// MARK: - Preview

#Preview("Terms of Service") {
    NavigationStack {
        LegalDocumentView(documentType: .terms)
    }
    .preferredColorScheme(.dark)
}

#Preview("Privacy Policy") {
    NavigationStack {
        LegalDocumentView(documentType: .privacy)
    }
    .preferredColorScheme(.dark)
}

#Preview("Health Disclosure") {
    NavigationStack {
        LegalDocumentView(documentType: .healthDisclosure)
    }
    .preferredColorScheme(.dark)
}
