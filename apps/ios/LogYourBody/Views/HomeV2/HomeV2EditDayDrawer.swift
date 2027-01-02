//
// HomeV2EditDayDrawer.swift
// LogYourBody
//
import SwiftUI

enum HomeV2EditDayCopy {
    static let day = "Day"
    static let photo = "Photo"
    static let add = "Add"
    static let delete = "Delete"
    static let healthCopy = "Apple Health keeps its own copy"
    static let saveAgain = "Check your connection, then save it again."
    static let deleteAgain = "Check your connection, then delete it again."
    static let leave = "Leave it as it was"

    static func deleteTitle(_ day: String) -> String { "Delete \(day)?" }
    static func notSaved(_ day: String) -> String { "\(day) isn’t changed yet" }
    static func notDeleted(_ day: String) -> String { "\(day) is still here" }

    /// What goes, what stays, and whether there is a way back.
    static func deleteDetail(hasPhoto: Bool, keepsHealthCopy: Bool) -> String {
        let last = keepsHealthCopy ? "Apple Health keeps its copy." : "You can’t get it back."
        return hasPhoto ? "Its photo goes too. \(last)" : last
    }
}

enum HomeV2EditDayField: Hashable {
    case weight
    case bodyFat
}

/// What the drawer shows about one day before anything is typed.
struct HomeV2EditDayModel {
    let date: Date
    let unit: String
    var weight: Double?
    var bodyFat: Double?
    var photoURL: String?
    var keepsHealthCopy = false
    var now = Date()
}

/// One day, editable: its weight, body fat and photo, with Save in the header
/// and Delete at the bottom. Deleting, and anything that didn't go through,
/// replaces the rows in the same drawer, so what was typed is never lost.
struct HomeV2EditDayDrawer: View {
    enum Step: Equatable {
        case editing
        case confirmingDelete
        case notSaved
        case notDeleted
    }

    private struct Problem: Equatable {
        let field: HomeV2EditDayField
        let text: String
    }

    let model: HomeV2EditDayModel
    let onSave: (_ weight: Double?, _ bodyFat: Double?) async -> Bool
    let onDelete: () async -> Bool
    let onPhoto: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var step: Step
    @State private var weightText: String
    @State private var bodyFatText: String
    @State private var problem: Problem?
    @State private var saveAttempt = 0
    @State private var isBusy = false
    @State private var height: CGFloat = 360
    @FocusState private var focus: HomeV2EditDayField?

    init(
        model: HomeV2EditDayModel,
        step: Step = .editing,
        onSave: @escaping (_ weight: Double?, _ bodyFat: Double?) async -> Bool,
        onDelete: @escaping () async -> Bool,
        onPhoto: @escaping () -> Void
    ) {
        self.model = model
        self.onSave = onSave
        self.onDelete = onDelete
        self.onPhoto = onPhoto
        _step = State(initialValue: step)
        _weightText = State(initialValue: model.weight.map { HomeV2WeightStepPolicy.text($0) } ?? "")
        _bodyFatText = State(initialValue: model.bodyFat.map { String(format: "%.1f", $0) } ?? "")
    }

    private var shortDay: String { HomeV2ContextCopy.shortDay(model.date, now: model.now) }

    var body: some View {
        Group {
            switch step {
            case .editing:
                editor
            case .confirmingDelete:
                confirmation
            case .notSaved:
                SetupDrawer(
                    title: HomeV2EditDayCopy.notSaved(shortDay), detail: HomeV2EditDayCopy.saveAgain,
                    main: SetupAction(title: HomeV2YouPageCopy.tryAgain, identifier: "home_v2_edit_not_saved_retry") {
                        step = .editing
                        save()
                    },
                    quiet: SetupAction(title: HomeV2EditDayCopy.leave, identifier: "home_v2_edit_not_saved_leave") { dismiss() }
                )
            case .notDeleted:
                SetupDrawer(
                    title: HomeV2EditDayCopy.notDeleted(shortDay), detail: HomeV2EditDayCopy.deleteAgain,
                    main: SetupAction(title: HomeV2YouPageCopy.tryAgain, identifier: "home_v2_edit_not_deleted_retry") {
                        step = .confirmingDelete
                        delete()
                    },
                    quiet: SetupAction(title: HomeV2YouPageCopy.keepIt, identifier: "home_v2_edit_not_deleted_keep") { dismiss() }
                )
            }
        }
        .interactiveDismissDisabled(isBusy)
    }

    // MARK: - Editing

    private var editor: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(
                title: HomeV2ContextCopy.longDay(model.date, now: model.now), titleIdentifier: "home_v2_log_sheet"
            ) {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2YouPageCopy.close, identifier: "home_v2_edit_close"
                ) { dismiss() }
                .disabled(isBusy)
            } trailing: {
                HomeV2SmallButton(
                    title: HomeV2YouPageCopy.save, isBusy: isBusy, isEnabled: !isBusy, identifier: "home_v2_log_sheet_save",
                    action: save
                )
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.top, HomeV2Tokens.Space.tight)
            ScrollViewReader { proxy in
                ScrollView {
                    rows
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { measured in
                            height = measured + HomeV2Tokens.Header.height + HomeV2Tokens.Space.tight
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("home_v2_edit_content_scroll")
                .onChange(of: saveAttempt) { _, _ in
                    guard let problem else { return }
                    proxy.scrollTo(problem.text, anchor: .center)
                }
                .onChange(of: focus) { _, field in
                    guard dynamicTypeSize.isAccessibilitySize, let field else { return }
                    proxy.scrollTo(field, anchor: .center)
                }
            }
        }
        .disabled(isBusy)
        .drawer(height: height)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            field(
                .weight, title: HomeV2ContextCopy.weight, unit: model.unit, text: $weightText,
                identifier: "home_v2_log_sheet_value", spokenTitle: HomeV2ContextCopy.weight
            )
            field(
                .bodyFat, title: HomeV2ContextCopy.bodyFat, unit: "%", text: $bodyFatText,
                identifier: "home_v2_log_sheet_body_fat", spokenTitle: "Body fat percent"
            )
            HStack {
                label(HomeV2EditDayCopy.day)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                HomeV2DateTile(date: model.date, style: Calendar.current.isDateInToday(model.date) ? .highlighted : .quiet)
            }
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .accessibilityElement(children: .combine)
            photoRow
            if model.keepsHealthCopy {
                Text(HomeV2EditDayCopy.healthCopy)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, HomeV2Tokens.Space.compact)
            }
            HomeV2SmallButton(
                title: HomeV2EditDayCopy.delete, style: .destructive, identifier: "home_v2_log_sheet_delete"
            ) {
                focus = nil
                step = .confirmingDelete
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, HomeV2Tokens.Space.compact)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, HomeV2Tokens.Space.tight)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func field(
        _ field: HomeV2EditDayField, title: String, unit: String, text: Binding<String>, identifier: String, spokenTitle: String
    ) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
        return VStack(alignment: .leading, spacing: 0) {
            layout {
                label(title)
                    .accessibilityIdentifier("\(identifier)_label")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField(
                        "", text: text, prompt: Text(HomeV2EditDayCopy.add).foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                    .monospacedDigit()
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .tint(HomeV2Tokens.Colors.ink)
                    .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
                    .focused($focus, equals: field)
                    .accessibilityLabel(spokenTitle)
                    .accessibilityIdentifier(identifier)
                    if !text.wrappedValue.isEmpty {
                        Text(unit)
                            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(minHeight: HomeV2Tokens.rowHeight)
            if let problem, problem.field == field {
                Text(problem.text)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, HomeV2Tokens.Space.row)
                    .id(problem.text)
                    .accessibilityIdentifier("home_v2_log_sheet_error")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
        .id(field)
        .onChange(of: text.wrappedValue) { _, _ in
            if problem?.field == field { problem = nil }
        }
    }

    private var photoRow: some View {
        Button(action: onPhoto) {
            HStack {
                label(HomeV2EditDayCopy.photo)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                if let photoURL = model.photoURL {
                    SubjectPlateView(urlString: photoURL, size: HomeV2Tokens.thumbSize)
                        .clipShape(RoundedRectangle(cornerRadius: HomeV2Tokens.thumbRadius, style: .continuous))
                } else {
                    Text(HomeV2EditDayCopy.add)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                }
            }
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.photoURL == nil ? "Add progress photo" : "Replace progress photo")
        // The interaction scanner protects this name, so it never opens a real photo library.
        .accessibilityIdentifier("home_v2_log_sheet_photo_front")
    }

    // MARK: - Deleting

    private var confirmation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                Text(HomeV2EditDayCopy.deleteTitle(shortDay))
                    .font(HomeV2Tokens.Editor.display(size: HomeV2Tokens.TypeSize.lead, weight: .medium, relativeTo: .title3))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home_v2_log_sheet_delete_title")
                Text(HomeV2EditDayCopy.deleteDetail(hasPhoto: model.photoURL != nil, keepsHealthCopy: model.keepsHealthCopy))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                HStack(spacing: HomeV2Tokens.Space.tight) {
                    Spacer(minLength: 0)
                    HomeV2SmallButton(
                        title: HomeV2YouPageCopy.keepIt, style: .quiet, isEnabled: !isBusy,
                        identifier: "home_v2_log_sheet_delete_cancel"
                    ) { step = .editing }
                    HomeV2SmallButton(
                        title: HomeV2EditDayCopy.delete, isBusy: isBusy, style: .destructive, isEnabled: !isBusy,
                        identifier: "home_v2_log_sheet_delete_confirm", action: delete
                    )
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.top, HomeV2Tokens.Space.tight)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.margin)
            .padding(.bottom, HomeV2Tokens.Space.tight)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { measured in
                height = measured
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .drawer(height: height)
    }

    // MARK: - Writing

    private func save() {
        focus = nil
        saveAttempt += 1
        guard let weight = checked(.weight, { try HomeV2EntryEditPolicy.weight(
            text: weightText, initialValue: model.weight, unit: model.unit
        ) }), let bodyFat = checked(.bodyFat, { try HomeV2EntryEditPolicy.bodyFat(
            text: bodyFatText, initialValue: model.bodyFat
        ) }) else { return }
        problem = nil
        isBusy = true
        Task { @MainActor in
            let saved = await onSave(weight.value, bodyFat.value)
            isBusy = false
            guard saved else {
                step = .notSaved
                return
            }
            if weight.value != nil { NotificationManager.shared.recordWeighInLogged() }
            dismiss()
        }
    }

    private struct Checked {
        let value: Double?
    }

    /// Nil when the number can't be saved; the reason is then under its row.
    private func checked(_ field: HomeV2EditDayField, _ read: () throws -> Double?) -> Checked? {
        do {
            return Checked(value: try read())
        } catch {
            let range = switch field {
            case .weight: CheckInCopy.weightRange(HomeV2WeightStepPolicy.range(unit: model.unit), unit: model.unit)
            case .bodyFat: CheckInCopy.bodyFatRange(CheckInLimits.bodyFat)
            }
            problem = Problem(field: field, text: range)
            return nil
        }
    }

    private func delete() {
        isBusy = true
        Task { @MainActor in
            let deleted = await onDelete()
            isBusy = false
            if deleted {
                dismiss()
            } else {
                step = .notDeleted
            }
        }
    }
}

private extension View {
    func drawer(height: CGFloat) -> some View {
        presentationDetents([.height(height)])
            .presentationDragIndicator(.hidden)
            .presentationBackground(HomeV2Tokens.Colors.elevated)
            .preferredColorScheme(.dark)
            .drawerHitTargets()
    }
}
