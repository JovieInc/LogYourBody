import SwiftUI

// The GLP-1 tab of the Check-in sheet: the weekly dose (glp) and the medicine
// choice (glp-med). The tab starts on the last logged dose and never picks one;
// nothing is written until Save.
extension AddEntrySheet {
    var glp1ShowsMedicines: Bool {
        glp1ShowingMedicines || (!glp1IsLoadingMedications && glp1SelectedMedication == nil)
    }

    var glp1ShowsKeypad: Bool {
        glp1TypesDose || glp1Derived.chips.isEmpty
    }

    var glp1DisplayUnit: String {
        CheckInDosePolicy.displayUnit(glp1DoseUnit.isEmpty ? (glp1UnitForSelectedMedication ?? "mg") : glp1DoseUnit)
    }

    func applyGlp1(to model: inout CheckInScreenModel) {
        if glp1IsLoadingMedications, glp1SelectedMedication == nil {
            model.caption = CheckInCaptionModel(text: CheckInCopy.loadingMedicines, identifier: "glp1_loading")
            return
        }
        guard let medication = glp1SelectedMedication, !glp1ShowingMedicines else {
            model.heading = CheckInCopy.whichMedicine
            model.lower = .medicines(choices: CheckInMedicineChoice.all, selected: glp1PendingMedicine)
            return
        }
        let unit = glp1DisplayUnit
        let selected = glp1IsRestDay ? nil : Double(glp1Dose)
        let showsKeypad = glp1ShowsKeypad && !glp1IsRestDay
        model.number = CheckInNumberModel(
            text: glp1IsRestDay ? "0" : glp1Dose,
            placeholder: "0",
            unit: unit,
            size: HomeV2Tokens.TypeSize.bigNumberWeight,
            accent: HomeV2Tokens.Metric.dose,
            showsCaret: showsKeypad && checkInPanel == .keypad,
            label: CheckInCopy.doseValue,
            identifier: "glp1_dose_picker",
            spokenValue: glp1SelectedDoseAccessibilityValue,
            unitIdentifier: nil
        )
        let caption = CheckInDosePolicy.caption(
            context: CheckInDoseContext(medication: medication, doseUnit: unit),
            selected: selected,
            lastLogged: glp1Derived.lastLogged,
            isRestDay: glp1IsRestDay
        )
        model.caption = CheckInCaptionModel(text: caption, identifier: "glp1_dose_caption", isButton: true)
        let bars = CheckInDosePolicy.bars(points: glp1Derived.points, current: selected, now: selectedDate)
        if !bars.isEmpty {
            model.chart = .doses(bars: bars, axis: CheckInDosePolicy.axisLabels(bars), summary: glp1DoseSummary(unit: unit))
        }
        if showsKeypad {
            model.lower = .keypad(allowsDecimal: true)
        } else {
            model.lower = .doseChips(glp1Derived.chips.map { dose in
                CheckInDoseChip(
                    dose: dose,
                    title: Glp1DoseHistoryFormatter.numberText(dose),
                    isSelected: CheckInDosePolicy.isSameDose(dose, selected)
                )
            })
        }
    }

    func glp1DoseSummary(unit: String) -> String {
        guard let last = glp1Derived.lastLogged else { return "" }
        return "\(CheckInCopy.lastLogged) \(Glp1DoseHistoryFormatter.numberText(last)) \(unit)"
    }

    func refreshGlp1Derived() {
        glp1Derived = CheckInDosePolicy.derive(medication: glp1SelectedMedication, logs: glp1DoseLogs)
    }

    func selectGlp1Dose(_ dose: Double) {
        glp1IsRestDay = false
        glp1Dose = Glp1DoseHistoryFormatter.numberText(dose)
        glp1DoseIsPristine = true
        glp1Error = nil
        checkInSaveFailed = false
        HapticManager.shared.selection()
    }

    /// Next on "Which one do you take?". The chosen medicine stays in the
    /// sheet; Save writes it together with the dose.
    func confirmGlp1Medicine() {
        guard let pending = glp1PendingMedicine else {
            glp1ShowingMedicines = false
            return
        }
        if pending == CheckInMedicineChoice.somethingElseIdentifier {
            isPresentingGlp1AddMedication = true
            return
        }
        guard let choice = CheckInMedicineChoice.all.first(where: { $0.id == pending }) else { return }
        if let current = glp1SelectedMedication, choice.matches(current) {
            glp1ShowingMedicines = false
            return
        }
        if let saved = glp1Medications.last(where: { $0.endedAt == nil && choice.matches($0) }) {
            glp1DraftMedication = nil
            selectGlp1Medication(saved)
        } else if let draft = glp1DraftMedication, choice.matches(draft) {
            selectGlp1Medication(draft)
        } else {
            guard let userId = glp1UserId ?? authManager.currentUser?.id else { return }
            let draft = choice.medication(userId: userId, now: Date())
            glp1DraftMedication = draft
            selectGlp1Medication(draft)
        }
        glp1ShowingMedicines = false
    }

    func editCheckInDose(_ log: Glp1DoseLog) {
        editGlp1Dose(log)
        refreshGlp1Derived()
        let amount = Double(glp1Dose)
        glp1TypesDose = !glp1IsRestDay && !glp1Derived.chips.contains { CheckInDosePolicy.isSameDose($0, amount) }
        glp1DoseIsPristine = true
        checkInPanel = .keypad
    }

    var glp1RestDayBinding: Binding<Bool> {
        Binding(
            get: { glp1IsRestDay },
            set: { isRestDay in
                glp1IsRestDay = isRestDay
                glp1Error = nil
                if !isRestDay, glp1Dose.isEmpty, let last = glp1Derived.lastLogged {
                    glp1Dose = Glp1DoseHistoryFormatter.numberText(last)
                }
                checkInSaveFailed = false
            }
        )
    }

    // MARK: - Below the chips

    @ViewBuilder var glp1ExtraContent: some View {
        if glp1SelectedMedication != nil, !glp1ShowsMedicines, checkInPanel != .calendar {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(CheckInCopy.restDay, isOn: glp1RestDayBinding)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .tint(HomeV2Tokens.Colors.secondary)
                    .frame(minHeight: HomeV2Tokens.rowHeight)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                if !glp1Derived.chips.isEmpty {
                    let title = glp1TypesDose ? CheckInCopy.pickFromDoses : CheckInCopy.typeAnotherDose
                    glp1Row(title, identifier: "glp1_type_dose") {
                        glp1TypesDose.toggle()
                        glp1DoseIsPristine = true
                    }
                }
                if editingGlp1DoseLogId != nil {
                    glp1Row(CheckInCopy.stopEditing, identifier: "glp1_stop_editing") {
                        resetGlp1DoseEditing()
                        glp1TypesDose = false
                    }
                }
                TextField(
                    "",
                    text: $glp1DoseNotes,
                    prompt: Text(CheckInCopy.notesPlaceholder).foregroundStyle(HomeV2Tokens.Colors.tertiary)
                )
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .tint(HomeV2Tokens.Colors.ink)
                .frame(minHeight: HomeV2Tokens.rowHeight)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .accessibilityLabel(CheckInCopy.doseNotes)
                if !glp1Derived.recent.isEmpty {
                    glp1RecentDoses
                }
            }
            .padding(.top, HomeV2Tokens.Space.margin)
            .disabled(isSavingEntry)
        }
    }

    private func glp1Row(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeight, alignment: .leading)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var glp1RecentDoses: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(CheckInCopy.recentDoses)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, HomeV2Tokens.Space.margin)
                .accessibilityAddTraits(.isHeader)
            ForEach(glp1Derived.recent) { log in
                glp1DoseRow(log)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("glp1DoseHistorySection")
    }

    /// At accessibility sizes the actions move under the dose, so the words
    /// keep the full row width.
    private func glp1DoseRow(_ log: Glp1DoseLog) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HomeV2Tokens.Space.tight))
            : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(log.brand ?? CheckInTab.glp1.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                Text(glp1DoseRowDetail(log))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                if let notes = log.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(notes)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2SmallButton(title: CheckInCopy.edit, style: .quiet, identifier: "glp1DoseHistoryEditButton") {
                    editCheckInDose(log)
                }
                glp1DeleteButton(log)
            }
        }
        .frame(minHeight: HomeV2Tokens.rowHeight)
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
    }

    private func glp1DeleteButton(_ log: Glp1DoseLog) -> some View {
        Button {
            pendingDeleteGlp1DoseLog = log
        } label: {
            Image(systemName: "trash")
                .font(.system(size: HomeV2Tokens.TypeSize.title, weight: .regular))
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CheckInCopy.deleteDose)
        .accessibilityIdentifier("glp1DoseHistoryDeleteButton")
    }

    private func glp1DoseRowDetail(_ log: Glp1DoseLog) -> String {
        [Glp1DoseHistoryFormatter.doseText(log), Glp1DoseHistoryFormatter.dateText(log.takenAt)].joined(separator: " · ")
    }
}
