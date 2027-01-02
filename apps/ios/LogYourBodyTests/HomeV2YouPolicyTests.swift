//
// HomeV2YouPolicyTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

@MainActor
final class HomeV2YouPolicyTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testSectionsFollowTheDrawingInOrder() {
        XCTAssertEqual(HomeV2YouPolicy.sections.map(\.title), ["You", "App", "Plan", "Data", "Account"])
    }

    func testRowTitlesInEachSection() {
        let all = HomeV2YouAvailability(showsPhotoImport: true)
        let titles = HomeV2YouPolicy.sections.map { section in
            HomeV2YouPolicy.rows(in: section, availability: all).map(\.title)
        }
        XCTAssertEqual(titles, [
            ["Birthday", "Height", "Healthy range", "Goals"],
            ["Units", "Weigh-in reminder", "Face ID lock", "Apple Health", "Other connections"],
            ["Plan", "Restore purchases"],
            ["Bring in old photos", "Scan history", "Export everything", "Remove from Photos after import"],
            ["Active sessions", "Help and feedback", "Terms and privacy", "Delete account"]
        ])
    }

    func testBringInOldPhotosOnlyShowsWhereIntegrationsShowsIt() {
        let rows = HomeV2YouPolicy.rows(in: .data, availability: HomeV2YouAvailability(showsPhotoImport: false))
        XCTAssertFalse(rows.contains(.importPhotos))
        XCTAssertEqual(rows.first, .scanHistory)
        XCTAssertFalse(BulkProgressPhotoImportPolicy.isUnlocked(progressPhotoCount: 1, arguments: []))
        XCTAssertTrue(BulkProgressPhotoImportPolicy.isUnlocked(progressPhotoCount: 2, arguments: []))
    }

    func testTheActionButtonRowOnlyShowsOnPhonesThatHaveOne() {
        let with = HomeV2YouAvailability(showsPhotoImport: true, showsActionButton: true)
        XCTAssertEqual(
            HomeV2YouPolicy.rows(in: .app, availability: with).map(\.title),
            ["Units", "Weigh-in reminder", "Action button", "Face ID lock", "Apple Health", "Other connections"]
        )
        XCTAssertTrue(HomeV2YouRow.actionButton.showsChevron, "The app can't know whether the button is set")
    }

    func testWithNoPlanThePageKeepsOnlyTheAccountRows() {
        let accountOnly = HomeV2YouAvailability(showsPhotoImport: true, isAccountOnly: true)
        let sections = HomeV2YouPolicy.visibleSections(availability: accountOnly)
        XCTAssertEqual(sections.map(\.title), ["Plan", "Data", "Account"])
        XCTAssertEqual(
            sections.flatMap { HomeV2YouPolicy.rows(in: $0, availability: accountOnly) },
            [.plan, .restorePurchases, .export, .activeSessions, .help, .legal, .deleteAccount]
        )
        let everything = HomeV2YouAvailability(showsPhotoImport: true)
        XCTAssertEqual(HomeV2YouPolicy.visibleSections(availability: everything), HomeV2YouPolicy.sections)
    }

    func testRowsKeepTheSettingsIdentifiersUITestsUse() {
        XCTAssertEqual(HomeV2YouRow.birthday.identifier, "settings_profile_date_of_birth_row")
        XCTAssertEqual(HomeV2YouRow.height.identifier, "settings_profile_height_row")
        XCTAssertEqual(HomeV2YouRow.goals.identifier, "settings_tracking_link")
        XCTAssertEqual(HomeV2YouRow.units.identifier, "home_v2_settings_units")
        XCTAssertEqual(HomeV2YouRow.dailyWeighIn.identifier, "settings_daily_weigh_in_reminder_toggle")
        XCTAssertEqual(HomeV2YouRow.faceID.identifier, "home_v2_settings_face_id")
        XCTAssertEqual(HomeV2YouRow.otherConnections.identifier, "settings_integrations_link")
        XCTAssertEqual(HomeV2YouRow.plan.identifier, "settings_subscription_status_row")
        XCTAssertEqual(HomeV2YouRow.restorePurchases.identifier, "settings_restore_purchases_button")
        XCTAssertEqual(HomeV2YouRow.export.identifier, "home_v2_settings_export")
        XCTAssertEqual(HomeV2YouRow.deleteAccount.identifier, "home_v2_settings_delete")
        XCTAssertEqual(Set(HomeV2YouRow.allCases.map(\.identifier)).count, HomeV2YouRow.allCases.count)
    }

    func testChevronsMatchTheDrawing() {
        let withoutChevron: Set<HomeV2YouRow> = [
            .birthday, .height, .healthyRange, .goals, .units, .dailyWeighIn, .faceID, .removeFromPhotos
        ]
        for row in HomeV2YouRow.allCases {
            XCTAssertEqual(row.showsChevron, !withoutChevron.contains(row), row.rawValue)
        }
    }

    func testPlanTextIsProWithTheRenewalDateOrFree() {
        let renewal = utc.date(from: DateComponents(year: 2_027, month: 12, day: 23, hour: 12))!
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(HomeV2YouPolicy.planTitle(isSubscribed: true), "Pro")
        XCTAssertEqual(HomeV2YouPolicy.planTitle(isSubscribed: false), "No plan")
        XCTAssertEqual(
            HomeV2YouPolicy.planDetail(isSubscribed: true, isTrial: false, willRenew: true, expiration: renewal,
                                       calendar: utc, locale: locale),
            "Renews Dec 23, 2027"
        )
        XCTAssertEqual(
            HomeV2YouPolicy.planDetail(isSubscribed: true, isTrial: false, willRenew: false, expiration: renewal,
                                       calendar: utc, locale: locale),
            "Ends Dec 23, 2027"
        )
        XCTAssertEqual(
            HomeV2YouPolicy.planDetail(isSubscribed: true, isTrial: true, willRenew: true, expiration: renewal,
                                       calendar: utc, locale: locale),
            "Trial ends Dec 23, 2027"
        )
        XCTAssertEqual(
            HomeV2YouPolicy.planDetail(isSubscribed: false, isTrial: false, willRenew: false, expiration: nil),
            "See plans"
        )
        XCTAssertNil(
            HomeV2YouPolicy.planDetail(isSubscribed: true, isTrial: false, willRenew: true, expiration: nil),
            "Pro without a known date shows no empty value beside it"
        )
    }

    func testGoalsValueShowsTheDatedOutcomeWithItsDay() throws {
        let outcome = DatedOutcome(outcome: .init(metric: .weightKg, targetValue: 79.3787), outcomeDate: "2027-03-01")
        let summary = HomeV2YouPolicy.goalSummary(
            datedOutcome: outcome, weightGoalKilograms: 90, bodyFatGoal: 12, ffmiGoal: nil, system: .imperial
        )
        XCTAssertEqual(summary.text, "175 lb")
        let date = try XCTUnwrap(summary.date)
        let parts = HomeV2DateTileText.parts(
            for: date, calendar: HomeV2YouPolicy.outcomeDateCalendar, locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(parts.day, "1")
        XCTAssertEqual(parts.month, "Mar")
    }

    func testGoalsValueFallsBackThroughWeightBodyFatAndFFMI() {
        let weight = HomeV2YouPolicy.goalSummary(
            datedOutcome: nil, weightGoalKilograms: 80, bodyFatGoal: 12, ffmiGoal: 22, system: .metric
        )
        XCTAssertEqual(weight, HomeV2YouGoalSummary(value: "80", unit: "kg", date: nil))
        let bodyFat = HomeV2YouPolicy.goalSummary(
            datedOutcome: nil, weightGoalKilograms: nil, bodyFatGoal: 12.5, ffmiGoal: 22, system: .metric
        )
        XCTAssertEqual(bodyFat.text, "12.5%")
        let ffmi = HomeV2YouPolicy.goalSummary(
            datedOutcome: nil, weightGoalKilograms: nil, bodyFatGoal: nil, ffmiGoal: 22, system: .metric
        )
        XCTAssertEqual(ffmi.text, "22")
        XCTAssertEqual(
            HomeV2YouPolicy.goalSummary(datedOutcome: nil, weightGoalKilograms: nil, bodyFatGoal: nil, ffmiGoal: nil,
                                        system: .imperial),
            .notSet
        )
    }

    func testAFailedWritePutsTheOldValueBackAndSaysSo() {
        let failed = HomeV2YouPolicy.settle(previous: false, attempted: true, didSave: false)
        XCTAssertEqual(failed.value, false)
        XCTAssertEqual(failed.note, .couldNotSave)
        XCTAssertEqual(failed.note?.text, "Couldn’t save. Try again.")

        let saved = HomeV2YouPolicy.settle(previous: false, attempted: true, didSave: true)
        XCTAssertEqual(saved, HomeV2YouSaveResult(value: true, note: nil))

        let earlier = Date(timeIntervalSince1970: 0)
        let later = Date(timeIntervalSince1970: 3_600)
        XCTAssertEqual(HomeV2YouPolicy.settle(previous: earlier, attempted: later, didSave: false).value, earlier)
    }

    func testProfileFieldsQueuedForSyncAreNotFailures() {
        XCTAssertNil(HomeV2YouPolicy.profileNote(for: .synced, typed: "Alex"))
        XCTAssertEqual(HomeV2YouPolicy.profileNote(for: .queued, typed: "Alex"), .savedOnDevice)
        XCTAssertEqual(HomeV2YouRowNote.savedOnDevice.text, "Saved on this iPhone for now")
        let typed = HomeV2YouPolicy.typedText(.height(centimeters: 178, usesMetric: true))
        XCTAssertEqual(HomeV2YouPolicy.profileNote(for: nil, typed: typed)?.text, "178 cm isn’t saved yet")
    }

    func testNotesBelongToOneRowEach() {
        var notes = HomeV2YouNotes()
        notes.set(.couldNotSave, for: .row(.dailyWeighIn))
        notes.set(.savedOnDevice, for: .name)
        XCTAssertEqual(notes[.row(.dailyWeighIn)], .couldNotSave)
        XCTAssertNil(notes[.row(.birthday)])
        notes.set(nil, for: .row(.dailyWeighIn))
        XCTAssertNil(notes[.row(.dailyWeighIn)])
        XCTAssertEqual(notes[.name], .savedOnDevice)
    }

    func testTheNameMovesIntoTheTitleOnceItScrollsAway() {
        XCTAssertFalse(HomeV2YouPolicy.showsNameInTitle(nameBottom: 96))
        XCTAssertFalse(HomeV2YouPolicy.showsNameInTitle(nameBottom: 1))
        XCTAssertTrue(HomeV2YouPolicy.showsNameInTitle(nameBottom: 0))
        XCTAssertTrue(HomeV2YouPolicy.showsNameInTitle(nameBottom: -40))
    }

    func testSmallTexts() {
        XCTAssertEqual(HomeV2YouPolicy.unitsText(.imperial), "lb, ft")
        XCTAssertEqual(HomeV2YouPolicy.unitsText(.metric), "kg, cm")
        XCTAssertNil(HomeV2YouPolicy.countText(0))
        XCTAssertNil(HomeV2YouPolicy.countText(nil))
        XCTAssertEqual(HomeV2YouPolicy.countText(2), "2")
        XCTAssertEqual(HomeV2YouPolicy.appleHealthText(isAuthorized: true, syncEnabled: true), "On")
        XCTAssertEqual(HomeV2YouPolicy.appleHealthText(isAuthorized: true, syncEnabled: false), "Off")
        XCTAssertEqual(HomeV2YouPolicy.displayName(fullName: "  ", name: "Alex Moreno", email: "alex@example.com"),
                       "Alex Moreno")
        XCTAssertEqual(HomeV2YouPolicy.displayName(fullName: nil, name: nil, email: "alex@example.com"), "alex@example.com")
        XCTAssertEqual(HomeV2YouPolicy.initials(for: "Alex Moreno"), "AM")
        XCTAssertEqual(HomeV2YouPolicy.number(175.04), "175")
        XCTAssertEqual(HomeV2YouPolicy.number(175.46), "175.5")
        XCTAssertNil(HomeV2YouPolicy.reminderDetail(isEnabled: true, notificationsDenied: true))
        XCTAssertNotNil(HomeV2YouPolicy.reminderDetail(isEnabled: false, notificationsDenied: true))
    }

    func testProfileFieldEditsChangeOnlyTheirField() {
        let profile = UserProfile(
            id: "u1", email: "alex@example.com", username: nil, fullName: "Alex Moreno",
            dateOfBirth: nil, height: 170, heightUnit: "cm", gender: "male", activityLevel: nil,
            goalWeight: nil, goalWeightUnit: nil, onboardingCompleted: true
        )
        let renamed = ProfileFieldEdit.fullName("Alex M. Moreno").applied(to: profile)
        XCTAssertEqual(renamed.fullName, "Alex M. Moreno")
        XCTAssertEqual(renamed.height, 170)
        XCTAssertEqual(renamed.gender, "male")

        let taller = ProfileFieldEdit.height(centimeters: 178, usesMetric: false)
        XCTAssertEqual(taller.applied(to: profile).height, 178)
        XCTAssertEqual(taller.applied(to: profile).heightUnit, "in")
        XCTAssertEqual(taller.applied(to: profile).fullName, "Alex Moreno")
        XCTAssertEqual(taller.updates["heightUnit"] as? String, "in")
        XCTAssertEqual(taller.updates["height"] as? Double, 178)
    }

    func testGoalValuesSaveAndResetLikeSettings() {
        var values = PreferenceGoalValues(weightKilograms: nil, legacyWeight: 180, bodyFat: nil, ffmi: nil)
        XCTAssertTrue(values.migrateLegacyWeight(system: .imperial))
        XCTAssertNil(values.legacyWeight)
        XCTAssertNotNil(values.weightKilograms)
        values.save(15, for: .bodyFat, system: .imperial)
        XCTAssertEqual(values.valueText(for: .bodyFat, system: .imperial), "15.0%")
        XCTAssertTrue(values.hasCustomGoal)
        values.reset(.bodyFat)
        XCTAssertFalse(values.isCustom(.bodyFat))
        values.resetAll()
        XCTAssertFalse(values.hasCustomGoal)
        XCTAssertEqual(values.valueText(for: .weight, system: .imperial), "Not set")
    }
}
