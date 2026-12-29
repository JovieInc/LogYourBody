import SwiftUI
import UniformTypeIdentifiers

struct TrainingBenchmarkEntry: View {
    let draft: TrainingSessionDraft
    let store: TrainingBenchmarkStore
    let busy: Bool
    let history: [TrainingProgress.SessionHistory]
    let authorize: () -> Bool
    @State private var presented = false

    var body: some View {
        Button {
            if !busy && draft.ownsSession && authorize() { presented = true }
        } label: {
            Label("Compare with RP", systemImage: "rectangle.split.2x1")
                .frame(minHeight: JovieTokens.minimumHitTarget)
        }
        .disabled(busy)
        .accessibilityIdentifier("training_compare_rp")
        .sheet(isPresented: $presented) {
            if draft.ownsSession {
                TrainingBenchmarkView(
                    draft: draft, store: store, history: history,
                    canSave: { !busy && draft.ownsSession }
                )
            }
        }
    }
}

private struct TrainingBenchmarkView: View {
    let draft: TrainingSessionDraft
    let store: TrainingBenchmarkStore
    let history: [TrainingProgress.SessionHistory]
    let canSave: () -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var template: TrainingBenchmarkPlan?
    @State private var inputs = [TrainingBenchmarkInput]()
    @State private var reports = [TrainingBenchmarkReview]()
    @State private var pounds = true
    @State private var importing = false
    @State private var confirming = false
    @State private var locked = false
    @State private var busy = true
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                if busy { ProgressView("Reading comparison…") }
                if let message {
                    Section { Text(message).foregroundStyle(Color.appWarning) }
                }
                if !busy && draft.ownsSession {
                    if !locked && canStart {
                        editor
                    } else if !locked {
                        Text("Start the comparison before logging a set in your next workout.")
                    }
                    ForEach(reports) { review in
                        TrainingBenchmarkResults(review: review)
                    }
                }
            }
            .navigationTitle("RP comparison")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(busy)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .interactiveDismissDisabled(busy)
        .task { await refresh() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result { Task { await readTemplate(url) } }
        }
        .confirmationDialog("Save both plans for this session?", isPresented: $confirming) {
            Button("Save and lock") { Task { await save() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This snapshot stays on this device. You can still adjust the workout in each app.")
        }
    }

    private var canStart: Bool {
        canSave() && draft.ownsSession && draft.rows.isEmpty && draft.loggedSets.isEmpty &&
            !draft.isSaving && draft.session.executionPaused != true && !draft.session.safetyStop &&
            draft.nextSetRecommendation?.action != .symptomSafety && draft.session.executionEvents?.last?.kind != "ended"
    }

    @ViewBuilder
    private var editor: some View {
        Section("Before your first set") {
            Text("Follow RP. Pair only the same movements. Leave missing targets blank. Log each real set once per app.")
                .font(.footnote)
            Picker("RP load", selection: $pounds) {
                Text("lb").tag(true)
                Text("kg").tag(false)
            }
            .disabled(!inputs.isEmpty)
            if inputs.isEmpty {
                Button("Open comparison template…") { importing = true }
                    .accessibilityIdentifier("training_benchmark_import")
                if let template {
                    ForEach(template.days) { day in
                        Button(day.title) {
                            Task {
                                let prepared = await Task.detached { day.lifts.map(TrainingBenchmarkInput.init) }.value
                                if canStart && inputs.isEmpty { inputs = prepared }
                            }
                        }
                    }
                }
            }
        }
        Section("LYB · current plan") {
            ForEach(draft.session.exercises) { exercise in
                VStack(alignment: .leading) {
                    Text(exercise.name)
                    Text(TrainingBenchmarkReview.describe(.init(exercise)))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        Section("RP · copy today’s targets") {
            ForEach($inputs) { $input in
                TrainingBenchmarkEditor(input: $input, exercises: draft.session.exercises, pounds: pounds)
            }
            .onDelete { inputs.remove(atOffsets: $0) }
            if inputs.count < 16 {
                Button("Add RP movement") { inputs.append(TrainingBenchmarkInput()) }
            }
            Button("Save both plans") { confirming = true }
                .disabled(inputs.isEmpty)
                .accessibilityIdentifier("training_benchmark_lock")
        }
        Text("Check all sets and first-set targets against RP today, including deload changes. " +
            "Saving here never starts a workout or changes either app’s plan.")
            .font(.footnote)
    }

    private func readTemplate(_ url: URL) async {
        busy = true
        defer { busy = false }
        do {
            let plan = try await Task.detached { try TrainingBenchmarkPlan.read(url) }.value
            guard canStart else { return }
            template = plan
            message = nil
        } catch {
            message = TrainingBenchmarkError.invalidPlan.localizedDescription
        }
    }

    private func save() async {
        guard !busy, canStart else { return }
        busy = true
        defer { busy = false }
        let session = draft.session
        let rows = inputs
        let usePounds = pounds
        do {
            let data = try await Task.detached {
                let value = try TrainingBenchmark.freeze(session, inputs: rows, pounds: usePounds)
                return try JSONEncoder().encode(value)
            }.value
            guard canStart, draft.session == session else { throw TrainingBenchmarkError.changed }
            try await store.lock(data, sessionId: session.id)
            guard draft.ownsSession else { return }
            locked = true
            await refresh()
        } catch {
            message = (error as? TrainingBenchmarkError)?.localizedDescription ??
                "Couldn’t save. Reopen the comparison to check for an existing snapshot."
        }
    }

    private func refresh() async {
        guard draft.ownsSession else {
            dismiss()
            return
        }
        let session = draft.session
        let saved = draft.loggedSets
        let recent = history
        let storage = store
        busy = true
        defer { busy = false }
        do {
            let results = try await Task.detached {
                try await TrainingBenchmarkReview.load(session: session, saved: saved, history: recent, store: storage)
            }.value
            guard !Task.isCancelled, draft.ownsSession, draft.session.id == session.id else { return }
            reports = results.reviews
            locked = results.reviews.first?.id == session.id
            message = results.incomplete ? "Some older comparisons couldn’t be read." : nil
        } catch {
            locked = true
            message = "Couldn’t read comparisons on this device. Close and try again. Your workout is unchanged."
        }
    }
}

private struct TrainingBenchmarkEditor: View {
    @Binding var input: TrainingBenchmarkInput
    let exercises: [TrainingExercisePrescription]
    let pounds: Bool

    var body: some View {
        DisclosureGroup {
            TextField("RP movement", text: $input.name)
            Picker("LYB movement", selection: $input.exerciseId) {
                Text("Unmatched").tag("")
                ForEach(exercises) { exercise in Text(exercise.name).tag(exercise.id) }
            }
            Stepper("\(input.sets) working sets", value: $input.sets, in: 1...20)
            TextField("First-set reps", text: $input.reps).keyboardType(.numberPad)
            TextField("Target RIR", text: $input.rir).keyboardType(.numberPad)
            Toggle("Bodyweight only", isOn: $input.bodyweight)
            if !input.bodyweight {
                TextField(pounds ? "Load in lb" : "Load in kg", text: $input.load).keyboardType(.decimalPad)
                Text("Use the same basis in both apps, including per-hand loads.").font(.footnote)
            }
            if !input.exerciseId.isEmpty {
                Toggle("Same history, setup, warm-up, prior work and range of motion", isOn: $input.conditionsConfirmed)
                    .font(.footnote)
            }
        } label: {
            VStack(alignment: .leading) {
                Text(input.name.isEmpty ? "New movement" : input.name)
                Text("\(input.sets) sets · \(input.exerciseId.isEmpty ? "Unmatched" : "Paired")")
                if !input.range.isEmpty { Text("Opening range · \(input.range) reps") }
            }
            .font(.subheadline)
        }
        .onChange(of: input.exerciseId) { _, _ in input.conditionsConfirmed = false }
    }
}

private struct TrainingBenchmarkResults: View {
    let review: TrainingBenchmarkReview

    var body: some View {
        Section {
            Text("\(review.report.paired) of \(review.report.planned) RP set slots have an LYB record")
            Text("\(review.report.logged) saved in LYB · \(review.report.other) outside paired slots")
                .font(.footnote)
            ForEach(review.report.rows) { row in
                VStack(alignment: .leading, spacing: JovieTokens.tightGap) {
                    Text(row.target.name).font(.headline)
                    Text(TrainingBenchmarkReview.describe(row.target))
                    if let original = row.original {
                        Text("LYB · \(original.name) · \(TrainingBenchmarkReview.describe(original))")
                        if let latest = row.latest {
                            if latest != original { Text("Revised · \(TrainingBenchmarkReview.describe(latest))") }
                        } else { Text("No longer in the current workout") }
                        if let first = row.first {
                            Text("First · \(first.reps) reps · \(TrainingBenchmarkReview.loadLabel(first.loadKg)) · " +
                                "\(first.rir) RIR")
                        }
                        Text("\(row.logged) saved sets · \(row.totalReps) total reps")
                        if row.comparable, let result = row.first, let target = row.target.reps {
                            Text("First set minus target · RP \(result.reps - target) · LYB \(result.reps - original.reps)")
                        } else {
                            Text("First set unverified or conditions differ").foregroundStyle(.secondary)
                        }
                    } else { Text("No LYB match") }
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            ForEach(review.report.unmatched) { lift in
                Text("LYB only · \(lift.name) · \(TrainingBenchmarkReview.describe(lift))").font(.footnote)
            }
            Text("These are targets. Check RP for actual completed sets. Never repeat a set to fill a gap.")
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Text("\(review.title) · \(review.createdAt.formatted(date: .abbreviated, time: .shortened))")
        }
    }
}
