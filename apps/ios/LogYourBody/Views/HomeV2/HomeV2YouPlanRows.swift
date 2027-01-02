//
// HomeV2YouPlanRows.swift
// LogYourBody
//
import SwiftUI

/// The goal and the day it is for.
struct HomeV2YouGoalsRow: View {
    let goals: PreferenceGoalValues
    let datedOutcome: DatedOutcome?
    let system: MeasurementSystem

    var body: some View {
        let summary = HomeV2YouPolicy.goalSummary(
            datedOutcome: datedOutcome, weightGoalKilograms: goals.weightKilograms, bodyFatGoal: goals.bodyFat,
            ffmiGoal: goals.ffmi, system: system
        )
        let spokenDate = summary.date.map {
            HomeV2DateTileText.parts(for: $0, calendar: HomeV2YouPolicy.outcomeDateCalendar).spoken
        }
        HomeV2YouLinkRow(
            row: .goals, route: .goals, spokenValue: [summary.text, spokenDate].compactMap { $0 }.joined(separator: ", by ")
        ) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2RowValue(value: summary.value, unit: summary.unit)
                if let date = summary.date {
                    HomeV2DateTile(date: date, calendar: HomeV2YouPolicy.outcomeDateCalendar)
                }
            }
        }
    }
}

/// Pro and when it renews, or a way to the plans.
struct HomeV2YouPlanRow: View {
    let snapshot: HomeV2YouSnapshot
    let onSeePlans: () -> Void

    var body: some View {
        let detail = HomeV2YouPolicy.planDetail(
            isSubscribed: snapshot.isSubscribed, isTrial: snapshot.isTrial,
            willRenew: snapshot.willRenew, expiration: snapshot.expiration
        )
        let title = HomeV2YouPolicy.planTitle(isSubscribed: snapshot.isSubscribed)
        Group {
            if snapshot.isSubscribed {
                NavigationLink(value: HomeV2YouRoute.plan) { content(title, detail) }
            } else {
                Button(action: onSeePlans) { content(title, detail) }
            }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: "\(HomeV2YouRow.plan.title), \(title)", value: detail, note: nil)
        .accessibilityIdentifier(HomeV2YouRow.plan.identifier)
    }

    private func content(_ title: String, _ detail: String?) -> some View {
        HomeV2YouRowContent(title: title, showsChevron: true) {
            if let detail { HomeV2YouValue(text: detail) }
        }
    }
}

/// Restore purchases, with a spinner in place of the chevron while it looks.
struct HomeV2YouRestoreRow: View {
    let isRestoring: Bool
    let note: HomeV2YouRowNote?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HomeV2YouRowContent(title: HomeV2YouRow.restorePurchases.title, note: note, showsChevron: !isRestoring) {
                if isRestoring { ProgressView() }
            }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(
            title: HomeV2YouRow.restorePurchases.title, value: isRestoring ? "In progress" : nil, note: note
        )
        .accessibilityIdentifier(HomeV2YouRow.restorePurchases.identifier)
        .disabled(isRestoring)
        .accessibilityHint("Attempts to restore your active subscription.")
    }
}
