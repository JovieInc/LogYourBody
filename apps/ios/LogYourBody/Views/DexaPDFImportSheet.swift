import SwiftUI

struct DexaPDFFileSelection: Identifiable {
    let id = UUID()
    let url: URL
}

extension Notification.Name {
    static let dexaPDFReceived = Notification.Name("dexaPDFReceived")
}

/// What the import sheet says after reading and saving a report.
enum DexaPDFImportMessagePolicy {
    static let noScansFound =
        "No scan results were found in this PDF. Try the full report from your provider, or add the numbers in Add Entry."
    static let unusableScans = "These scans were missing a date or weight, so nothing was added."

    static func readErrorMessage(for scans: [DexaPDFScan]) -> String? {
        scans.isEmpty ? noScansFound : nil
    }

    static func savedSummary(resultCount: Int, metricCount: Int, skippedDuplicateCount: Int) -> String {
        guard resultCount > 0 else {
            return skippedDuplicateCount > 0 ? "These scans were already imported." : unusableScans
        }
        let scanWord = resultCount == 1 ? "scan" : "scans"
        let timelineWord = metricCount == 1 ? "dated timeline entry" : "dated timeline entries"
        return "Added \(resultCount) \(scanWord) and \(metricCount) new \(timelineWord)."
    }
}

struct DexaPDFImportSheet: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    let fileURL: URL
    /// Called with the parsed scans after they are saved; the sheet then closes.
    var onSaved: (([DexaPDFScan]) -> Void)?

    @State private var scans: [DexaPDFScan] = []
    @State private var isReading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var savedSummary: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Selected report") {
                    Label(fileURL.lastPathComponent, systemImage: "doc.text")
                        .lineLimit(2)
                    Text("The scan values are extracted from this PDF. The original file is not saved to your account.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    if isReading {
                        ProgressView("Reading report…")
                    } else if let savedSummary {
                        Label(savedSummary, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.appSuccess)
                    } else if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.appError)
                    } else {
                        ForEach(Array(scans.enumerated()), id: \.offset) { _, scan in
                            scanRow(scan)
                        }

                        Button {
                            saveScans()
                        } label: {
                            if isSaving {
                                ProgressView("Saving scans…")
                            } else {
                                Label("Add to timeline", systemImage: "plus.circle")
                            }
                        }
                        .disabled(isSaving)
                        .accessibilityIdentifier("dexa_pdf_import_save")
                    }
                } header: {
                    Text("Scan history")
                } footer: {
                    Text("Existing entries on the same date are kept. Every scan is saved with its source and date.")
                }
            }
            .readerWidth(.form, background: Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Import scan PDF")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    dismiss()
                } label: {
                    Text("Close")
                        .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("dexa_pdf_import_close_button")
                .padding(.horizontal, JovieTokens.screenInset)
                .padding(.vertical, JovieTokens.itemGap)
                .readerWidth(.form)
            }
            .task {
                await readReport()
            }
        }
    }

    private func scanRow(_ scan: DexaPDFScan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(scan.date)
                .font(.headline)
            Text(PDFScanProvenance(source: scan.source).displayLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(measurementSummary(for: scan))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func measurementSummary(for scan: DexaPDFScan) -> String {
        var values = ["\(scan.weight.formatted(.number.precision(.fractionLength(0...1)))) \(scan.weightUnit)"]
        if let bodyFat = scan.bodyFatPercentage {
            values.append("\(bodyFat.formatted(.number.precision(.fractionLength(0...1))))% body fat")
        }
        return values.joined(separator: " · ")
    }

    @MainActor
    private func readReport() async {
        let didStartAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess { fileURL.stopAccessingSecurityScopedResource() }
        }

        do {
            guard authManager.currentUser?.id != nil,
                  let accessToken = await authManager.getAccessToken() else {
                throw DexaPDFImportError.server("Sign in before importing a scan.")
            }
            let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            scans = try await DexaPDFImportCoordinator.shared.parse(
                fileData: data,
                fileName: fileURL.lastPathComponent,
                accessToken: accessToken
            )
            errorMessage = DexaPDFImportMessagePolicy.readErrorMessage(for: scans)
            isReading = false
        } catch {
            errorMessage = error.localizedDescription
            isReading = false
        }
    }

    private func saveScans() {
        guard let userId = authManager.currentUser?.id else {
            errorMessage = "Sign in before importing a scan."
            return
        }

        isSaving = true
        Task { @MainActor in
            do {
                let plan = try await DexaPDFImportCoordinator.shared.save(scans: scans, userId: userId)
                if let onSaved {
                    isSaving = false
                    onSaved(scans)
                    dismiss()
                    return
                }
                savedSummary = DexaPDFImportMessagePolicy.savedSummary(
                    resultCount: plan.results.count,
                    metricCount: plan.metrics.count,
                    skippedDuplicateCount: plan.skippedDuplicateCount
                )
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
