import PhotosUI
import SwiftUI
import UIKit

enum BugReportCopy {
    static let title = "Report a problem"
    static let headline = "Tell us what happened"
    static let detail = "Add a screenshot if it helps."
    static let shake = "Shake \(ProductDevice.name) to report"
    static let placeholder = "What did you expect, and what happened instead?"
    static let send = "Send"
    static let addThis = "Add this screenshot"
    static let choose = "Add a screenshot"
    static let includes = "Sends your name, email and \(ProductDevice.name) model too."
}

/// The name of the device in the hand, for the words on these pages.
enum ProductDevice {
    static let name = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
}

/// Where a report starts: what it is for, and whether a shake brings it up.
struct BugReportPromptSheet: View {
    @EnvironmentObject var bugReportManager: BugReportManager
    var leave = HomeV2YouPageLeave.close
    @State private var showsForm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HomeV2YouPage(title: BugReportCopy.title, leave: leave, backdrop: .picture(.formSide)) {
            HomeV2YouHeadline(title: BugReportCopy.headline, detail: BugReportCopy.detail)
                .padding(.bottom, HomeV2Tokens.Space.compact)
            HomeV2YouRowContent(title: BugReportCopy.shake) {
                HomeV2Switch(
                    isOn: $bugReportManager.isShakeToReportEnabled, label: BugReportCopy.shake, identifier: "bug_report_shake"
                )
            }
        } footer: {
            HomeV2YouFooter(main: SetupAction(title: BugReportCopy.title, identifier: "bug_report_start") { showsForm = true })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bug_report_prompt")
        .sheet(isPresented: $showsForm) {
            BugReportFormView(onSent: { dismiss() })
                .environmentObject(bugReportManager)
        }
        .onChange(of: showsForm) { _, isShown in bugReportManager.isFormPresented = isShown }
    }
}

struct BugReportFormView: View {
    @EnvironmentObject var bugReportManager: BugReportManager
    @Environment(\.dismiss) private var dismiss
    var onSent: () -> Void = {}
    @FocusState private var isTyping: Bool
    @State private var pick: PhotosPickerItem?

    var body: some View {
        HomeV2YouPage(title: BugReportCopy.title, leave: .close, leaveIdentifier: "bug_report_close", backdrop: .drawer) {
            HomeV2SmallButton(
                title: BugReportCopy.send, isEnabled: bugReportManager.canSubmit, identifier: "bug_report_send", action: send
            )
        } content: {
            message
            screenshot
            Text(BugReportCopy.includes)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, HomeV2Tokens.Space.tight)
        } footer: { EmptyView() }
        .onAppear {
            isTyping = true
            AppServicePorts.analyticsTracker.track(
                event: "bug_report_form_opened",
                properties: ["has_screenshot": bugReportManager.screenshotData != nil ? "true" : "false"]
            )
        }
        .worldClassScreen(.bugReport)
    }

    private var message: some View {
        TextField(
            BugReportCopy.headline, text: $bugReportManager.message,
            prompt: Text(BugReportCopy.placeholder).foregroundStyle(HomeV2Tokens.Colors.tertiary), axis: .vertical
        )
        .scaledSystemFont(size: HomeV2Tokens.TypeSize.lead, relativeTo: .body)
        .foregroundStyle(HomeV2Tokens.Colors.ink)
        .tint(HomeV2Tokens.Colors.ink)
        .lineLimit(5...12)
        .focused($isTyping)
        .onChange(of: bugReportManager.message) { _, typed in
            if typed.count > BugReportManager.maxMessageLength {
                bugReportManager.message = String(typed.prefix(BugReportManager.maxMessageLength))
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.vertical, HomeV2Tokens.Space.inset)
        .accessibilityIdentifier("bug_report_message")
    }

    @ViewBuilder private var screenshot: some View {
        if let data = bugReportManager.screenshotData, let image = UIImage(data: data) {
            HomeV2YouRowContent(title: BugReportCopy.addThis) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: JovieTokens.actionControlHeight, height: JovieTokens.minimumHitTarget)
                        .clipShape(RoundedRectangle(cornerRadius: HomeV2Tokens.Space.tight, style: .continuous))
                        .accessibilityHidden(true)
                    HomeV2Switch(
                        isOn: $bugReportManager.includeScreenshot, label: BugReportCopy.addThis,
                        identifier: "bug_report_screenshot"
                    )
                }
            }
        } else {
            PhotosPicker(selection: $pick, matching: .screenshots) {
                HomeV2YouRowContent(title: BugReportCopy.choose, showsChevron: true) { EmptyView() }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bug_report_choose_screenshot")
            .onChange(of: pick) { _, item in
                Task {
                    guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
                    bugReportManager.attach(screenshot: data)
                }
            }
        }
    }

    private func send() {
        HapticManager.shared.buttonTap()
        bugReportManager.submit()
        dismiss()
        onSent()
    }
}
