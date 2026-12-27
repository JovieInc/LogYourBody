import SwiftUI

// The approved Check-in sheet (LYB-433). The view is `CheckInScreen`; this
// extension builds its model from the sheet's state and handles its actions.
extension AddEntrySheet {
    var currentSystem: MeasurementSystem {
        MeasurementSystem.fromStored(rawValue: measurementSystem)
    }

    var resolvedWeightUnit: String {
        weightUnit.isEmpty ? currentSystem.weightUnit : weightUnit
    }

    var entryScreen: WorldClassScreen {
        switch selectedTab {
        case 0: .logWeight
        case 1: .logBodyFat
        case 2: .addProgressPhoto
        case 3: .glp1CheckIn
        default: .logWeight
        }
    }

    var isHomeV2WeightEntry: Bool {
        isHomeV2LogEntry && selectedTab == 0
    }

    var checkInTab: CheckInTab {
        CheckInTab(rawValue: selectedTab) ?? .weight
    }

    var canDismissCheckIn: Bool {
        NativeSheetPresentationPolicy.canDismissAddEntry(isSaving: isSavingEntry, isProcessing: isProcessingPhotos)
    }

    var body: some View {
        CheckInScreen(model: checkInModel, actions: checkInActions) {
            checkInExtra
        }
        .readerWidth(.form)
        .worldClassScreen(entryScreen)
        .interactiveDismissDisabled(!canDismissCheckIn)
        .standardErrorAlert(isPresented: $showError, message: errorMessage)
        .alert("Delete Photos After Import?", isPresented: $showDeletePhotosPrompt) {
            Button("Keep Photos", role: .cancel) {
                deletePhotosAfterImport = false
                hasPromptedDeletePhotos = true
            }
            Button("Delete After Import") {
                deletePhotosAfterImport = true
                hasPromptedDeletePhotos = true
            }
        } message: {
            Text(
                "Would you like to automatically delete photos from your camera roll after importing them into the app? " +
                    "You can change this later in Settings."
            )
        }
        .sheet(isPresented: $isPresentingGlp1AddMedication) {
            if let userId = glp1UserId {
                Glp1AddMedicationView(userId: userId) { medication in
                    glp1DraftMedication = nil
                    glp1Medications.append(medication)
                    selectGlp1Medication(medication)
                    glp1ShowingMedicines = false
                }
            }
        }
        .alert("Delete dose?", isPresented: glp1DeleteConfirmationBinding) {
            if let log = pendingDeleteGlp1DoseLog {
                Button("Delete dose", role: .destructive) {
                    deleteGlp1Dose(log)
                }
                .accessibilityIdentifier("glp1_dose_delete_confirm")
            }
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("glp1_dose_delete_cancel")
        } message: {
            if let log = pendingDeleteGlp1DoseLog {
                Text("This removes \(Glp1DoseHistoryFormatter.doseText(log)) from your dose history.")
            }
        }
        .onAppear {
            if weightUnit.isEmpty {
                weightUnit = currentSystem.weightUnit
            }
            loadGlp1MedicationsIfNeeded()
            AppServicePorts.analyticsTracker.track(event: "add_entry_view")
        }
        .task(id: authManager.currentUser?.id) {
            await checkInHistory.load(userId: authManager.currentUser?.id)
            applyCheckInHistoryDefaults()
        }
        .onChange(of: selectedTab) { _, _ in
            checkInPanel = .keypad
            checkInSaveFailed = false
            loadGlp1MedicationsIfNeeded()
        }
        .nativeSheetChrome(for: .addEntry, detent: $sheetDetent)
    }

    @ViewBuilder var checkInExtra: some View {
        switch checkInTab {
        case .photos:
            photoEntryView
        case .glp1:
            glp1ExtraContent
        case .weight, .bodyFat:
            EmptyView()
        }
    }

    // MARK: - Model

    var checkInModel: CheckInScreenModel {
        var model = CheckInScreenModel(
            tabs: CheckInTab.visible(includesGlp1: includesGlp1Entry),
            tab: checkInTab,
            tabsEnabled: !isSavingEntry && !isProcessingPhotos,
            header: checkInHeaderModel,
            action: checkInActionModel,
            contentIdentifier: isHomeV2WeightEntry ? "home_v2_log_sheet_content" : "add_entry_content"
        )
        switch checkInTab {
        case .weight, .bodyFat:
            applyMeasurement(to: &model)
        case .glp1:
            applyGlp1(to: &model)
        case .photos:
            break
        }
        if checkInPanel == .calendar {
            model.chart = nil
            model.lower = .calendar(
                month: checkInMonth ?? CheckInCalendarMonth.make(containing: selectedDate),
                selectedKey: BodyMetricLocalDate.key(for: selectedDate),
                loggedDays: checkInHistory.history.loggedDays
            )
        }
        return model
    }

    var checkInHeaderModel: CheckInHeaderModel {
        CheckInHeaderModel(
            title: CheckInCopy.headerTitle(for: selectedDate),
            titleIdentifier: isHomeV2LogEntry ? "home_v2_log_sheet" : "add_entry_title",
            date: selectedDate,
            isToday: Calendar.current.isDateInToday(selectedDate),
            dateIdentifier: isHomeV2LogEntry ? "home_v2_log_sheet_date" : "add_entry_date",
            canClose: canDismissCheckIn
        )
    }

    var checkInActionModel: CheckInActionModel {
        let choosesMedicine = checkInTab == .glp1 && glp1ShowsMedicines
        let title: String
        if checkInTab == .photos {
            title = saveButtonText
        } else if choosesMedicine {
            title = CheckInCopy.next
        } else {
            title = CheckInCopy.saveTitle(for: selectedDate, isRetry: checkInSaveFailed)
        }
        let isEnabled = choosesMedicine
            ? glp1PendingMedicine != nil || glp1SelectedMedication != nil
            : NativeSheetPresentationPolicy.canSubmitAddEntry(
                canSave: canSave, isSaving: isSavingEntry, isProcessing: isProcessingPhotos
            )
        return CheckInActionModel(
            title: title,
            isEnabled: isEnabled,
            isBusy: isSavingEntry || isProcessingPhotos,
            identifier: isHomeV2LogEntry ? "home_v2_log_sheet_save" : "add_entry_save_button"
        )
    }

    func applyMeasurement(to model: inout CheckInScreenModel) {
        let isWeight = checkInTab == .weight
        let text = isWeight ? weight : bodyFat
        let rangeMessage = CheckInLimits.rangeMessage(tab: checkInTab, text: text, unit: resolvedWeightUnit)
        let accent = isWeight ? HomeV2Tokens.Metric.weight : HomeV2Tokens.Metric.bodyFat
        model.number = CheckInNumberModel(
            text: text,
            placeholder: "0",
            unit: isWeight ? CheckInCopy.unitLabel(resolvedWeightUnit) : "%",
            size: isWeight ? HomeV2Tokens.TypeSize.bigNumberWeight : HomeV2Tokens.TypeSize.bigNumberBodyFat,
            accent: accent,
            showsCaret: checkInPanel == .keypad,
            label: isWeight ? CheckInCopy.weightValue : CheckInCopy.bodyFatValue,
            identifier: measurementValueIdentifier(isWeight: isWeight),
            spokenValue: text.isEmpty ? CheckInCopy.empty : text,
            unitIdentifier: isWeight ? (isHomeV2LogEntry ? "home_v2_log_sheet_unit" : "add_entry_weight_unit") : nil
        )
        model.caption = measurementCaption(isWeight: isWeight, rangeMessage: rangeMessage)
        let history = checkInHistory.history
        let trend = isWeight ? history.weightTrend : history.bodyFatTrend
        if !trend.isEmpty {
            model.chart = .trend(CheckInTrendModel(
                model: trend,
                accent: accent,
                isDimmed: rangeMessage != nil,
                label: isWeight ? CheckInCopy.weightTrend : CheckInCopy.bodyFatTrend
            ))
        }
        if !isWeight, checkInPanel == .sources {
            model.lower = .sources(
                choices: CheckInSource.choices(selected: bodyFatMethod),
                selected: bodyFatMethod,
                dated: history.lastDateByMethod
            )
        } else {
            model.lower = .keypad(allowsDecimal: true)
        }
    }

    func measurementCaption(isWeight: Bool, rangeMessage: String?) -> CheckInCaptionModel {
        let normal: String
        if isWeight {
            let reading = checkInHistory.history.latest(before: selectedDate, with: \.weightKilograms)
            let previous = reading.flatMap { reading in
                reading.weightKilograms.map { CheckInPreviousReading(date: reading.date, value: displayWeight($0)) }
            }
            normal = CheckInCopy.weightChange(
                current: HomeV2WeightStepPolicy.parse(weight), previous: previous, unit: resolvedWeightUnit
            )
        } else if checkInPanel == .sources {
            normal = CheckInCopy.whereFrom
        } else {
            normal = CheckInCopy.bodyFatSource(method: bodyFatMethod, isFromLastTime: bodyFatMethodIsFromLastTime)
        }
        let text = CheckInCopy.caption(saveFailed: checkInSaveFailed, rangeMessage: rangeMessage, normal: normal)
        guard !isWeight else {
            let identifier = isHomeV2LogEntry ? "home_v2_log_sheet_caption" : "add_entry_caption"
            return CheckInCaptionModel(text: text, identifier: identifier)
        }
        return CheckInCaptionModel(
            text: text,
            identifier: "home_v2_body_fat_method",
            isButton: true,
            label: text == normal ? CheckInCopy.methodLabel : text,
            value: CheckInSource.title(for: bodyFatMethod)
        )
    }

    func measurementValueIdentifier(isWeight: Bool) -> String {
        guard isWeight else { return "add_entry_body_fat_value" }
        return isHomeV2LogEntry ? "home_v2_log_sheet_value" : "add_entry_weight_value"
    }

    func displayWeight(_ kilograms: Double) -> Double {
        HomeV2WeightStepPolicy.rounded(resolvedWeightUnit == "kg" ? kilograms : kilograms.kgToLbs)
    }

    // MARK: - Actions

    var checkInActions: CheckInActions {
        CheckInActions(
            close: closeCheckIn,
            selectTab: { selectedTab = $0.rawValue },
            toggleCalendar: toggleCheckInCalendar,
            press: pressCheckInKey,
            adjust: adjustCheckInValue,
            toggleUnit: toggleCheckInUnit,
            tapCaption: tapCheckInCaption,
            selectSource: selectCheckInSource,
            shiftMonth: shiftCheckInMonth,
            selectDay: selectCheckInDay,
            selectDose: selectGlp1Dose,
            selectMedicine: { glp1PendingMedicine = $0 },
            primary: checkInPrimary
        )
    }

    func closeCheckIn() {
        guard canDismissCheckIn else { return }
        dismiss()
    }

    func checkInPrimary() {
        if checkInTab == .glp1, glp1ShowsMedicines {
            confirmGlp1Medicine()
        } else {
            saveEntry()
        }
    }

    func toggleCheckInCalendar() {
        guard checkInPanel != .calendar else {
            checkInPanel = .keypad
            return
        }
        checkInMonth = CheckInCalendarMonth.make(containing: selectedDate)
        checkInPanel = .calendar
    }

    func shiftCheckInMonth(_ months: Int) {
        checkInMonth = (checkInMonth ?? CheckInCalendarMonth.make(containing: selectedDate)).shifted(by: months)
    }

    func selectCheckInDay(_ day: Date) {
        let calendar = Calendar.current
        let now = Date()
        if calendar.isDate(day, inSameDayAs: now) {
            selectedDate = now
        } else {
            let time = calendar.dateComponents([.hour, .minute, .second], from: now)
            selectedDate = calendar.date(
                bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: time.second ?? 0, of: day
            ) ?? day
        }
        checkInPanel = .keypad
        checkInSaveFailed = false
        applyCheckInDayDefaults()
    }

    func pressCheckInKey(_ key: CheckInKey) {
        switch checkInTab {
        case .weight:
            var entry = CheckInNumberEntry(text: weight, isPristine: weightIsPristine)
            entry.press(key)
            weight = entry.text
            weightIsPristine = entry.isPristine
            validateWeight(weight)
        case .bodyFat:
            var entry = CheckInNumberEntry(text: bodyFat, isPristine: bodyFatIsPristine)
            entry.press(key)
            bodyFat = entry.text
            bodyFatIsPristine = entry.isPristine
            validateBodyFat(bodyFat)
        case .glp1:
            var entry = CheckInNumberEntry(text: glp1Dose, isPristine: glp1DoseIsPristine, fractionDigits: 2, integerDigits: 4)
            entry.press(key)
            glp1Dose = entry.text
            glp1DoseIsPristine = entry.isPristine
            glp1IsRestDay = false
            validateGlp1Dose(glp1Dose)
        case .photos:
            return
        }
        checkInSaveFailed = false
        HapticManager.shared.selection()
    }

    func adjustCheckInValue(_ direction: Int) {
        switch checkInTab {
        case .weight:
            stepWeight(by: direction)
            weightIsPristine = false
        case .bodyFat:
            let limits = CheckInLimits.bodyFat
            let current = HomeV2WeightStepPolicy.parse(bodyFat) ?? limits.lowerBound
            let next = min(max(current + Double(direction) * HomeV2WeightStepPolicy.step, limits.lowerBound), limits.upperBound)
            bodyFat = HomeV2WeightStepPolicy.text(next)
            bodyFatIsPristine = false
            validateBodyFat(bodyFat)
        case .photos, .glp1:
            return
        }
        checkInSaveFailed = false
    }

    func toggleCheckInUnit() {
        let previous = resolvedWeightUnit
        let next = previous == "kg" ? "lbs" : "kg"
        weightUnit = next
        updateWeightUnit(from: previous, to: next)
    }

    func tapCheckInCaption() {
        switch checkInTab {
        case .bodyFat:
            checkInPanel = checkInPanel == .sources ? .keypad : .sources
        case .glp1:
            glp1PendingMedicine = glp1SelectedMedication.flatMap { current in
                CheckInMedicineChoice.all.first { $0.matches(current) }?.id
            }
            glp1ShowingMedicines = true
        case .weight, .photos:
            break
        }
    }

    func selectCheckInSource(_ method: String?) {
        bodyFatMethod = method
        bodyFatMethodIsFromLastTime = false
        bodyFatMethodTouched = true
        checkInPanel = .keypad
        checkInSaveFailed = false
    }

    // MARK: - History defaults

    /// After history loads, an empty number starts on the latest reading and a
    /// new body fat reading starts on the last method. Prefilled values stay.
    func applyCheckInHistoryDefaults() {
        let history = checkInHistory.history
        if weight.isEmpty, let kilograms = weightReading(in: history)?.weightKilograms {
            weight = HomeV2WeightStepPolicy.text(displayWeight(kilograms))
            weightIsPristine = true
        }
        if bodyFat.isEmpty, !bodyFatMethodTouched {
            applyBodyFatDefault(from: history)
        }
    }

    /// Another day: untouched numbers follow that day's reading.
    func applyCheckInDayDefaults() {
        let history = checkInHistory.history
        if weightIsPristine, let kilograms = weightReading(in: history)?.weightKilograms {
            weight = HomeV2WeightStepPolicy.text(displayWeight(kilograms))
            validateWeight(weight)
        }
        if bodyFatIsPristine, !bodyFatMethodTouched {
            applyBodyFatDefault(from: history)
        }
    }

    private func weightReading(in history: CheckInHistory) -> CheckInReading? {
        history.latest(on: selectedDate, with: \.weightKilograms)
            ?? history.latest(before: selectedDate, with: \.weightKilograms)
    }

    private func applyBodyFatDefault(from history: CheckInHistory) {
        if let day = history.latest(on: selectedDate, with: \.bodyFat), let value = day.bodyFat {
            bodyFat = HomeV2WeightStepPolicy.text(value)
            bodyFatMethod = day.bodyFatMethod
            bodyFatMethodIsFromLastTime = false
        } else if let previous = history.latest(before: selectedDate, with: \.bodyFat), let value = previous.bodyFat {
            let initial = CheckInSource.initialMethod(
                existingBodyFat: nil, recordedMethod: nil, lastMethod: previous.bodyFatMethod ?? history.lastBodyFatMethod
            )
            bodyFat = HomeV2WeightStepPolicy.text(value)
            bodyFatMethod = initial.method
            bodyFatMethodIsFromLastTime = initial.isFromLastTime
        } else {
            return
        }
        bodyFatIsPristine = true
        validateBodyFat(bodyFat)
    }
}
