//
// ScanPDFPicker.swift
// LogYourBody
//
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Picks a scan report from Files, then opens it. `onClose` runs once the report is put away.
    func scanPDFPicker(isPresented: Binding<Bool>, onClose: @escaping () -> Void) -> some View {
        modifier(ScanPDFPicker(isPresented: isPresented, onClose: onClose))
    }
}

private struct ScanPDFPicker: ViewModifier {
    @Binding var isPresented: Bool
    let onClose: () -> Void
    @State private var pdf: DexaPDFFileSelection?
    @State private var didNotOpen = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: picker, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): pdf = DexaPDFFileSelection(url: url)
                case .failure: didNotOpen = true
                }
            }
            .sheet(item: $pdf, onDismiss: onClose) { selection in
                DexaPDFImportSheet(fileURL: selection.url)
            }
            .sheet(isPresented: $didNotOpen) { problem }
            #if DEBUG
            .onChange(of: isPresented) { _, asked in
                guard asked, ScanPDFFixture.isOn else { return }
                isPresented = false
                pdf = DexaPDFFileSelection(url: ScanPDFFixture.file())
            }
            #endif
    }

    private var picker: Binding<Bool> {
        #if DEBUG
        if ScanPDFFixture.isOn { return .constant(false) }
        #endif
        return $isPresented
    }

    private var problem: some View {
        SetupDrawer(
            title: SetupScanFailure.unreadable.title, detail: SetupScanFailure.unreadable.detail,
            main: SetupAction(title: SetupScanFailure.unreadable.mainTitle, identifier: "scans_pdf_again") {
                didNotOpen = false
                isPresented = true
            },
            quiet: SetupAction(title: ScansCopy.notNow, identifier: "scans_pdf_not_now") { didNotOpen = false }
        )
    }
}

#if DEBUG
/// An empty report for the tests that only open and close the sheet.
enum ScanPDFFixture {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-lybUITestDexaPDFSheetFixture")

    private static let contents = """
    %PDF-1.1
    1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
    2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
    3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj
    trailer<</Root 1 0 R>>
    %%EOF
    """

    static func file() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lyb-ui-dexa-fixture.pdf")
        if !FileManager.default.fileExists(atPath: url.path) {
            let bytes = Data(contents.utf8)
            try? bytes.write(to: url, options: .atomic)
        }
        return url
    }
}
#endif
