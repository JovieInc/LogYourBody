//
// HomeV2ContextView.swift
// LogYourBody
//
import SwiftUI

/// One day: the week it is in, its photo, its numbers with where they came
/// from, the note, and one button.
struct HomeV2ContextView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let bodyMetrics: [BodyMetrics]
    @Binding var selectedDay: Date
    let detail: (Date) -> HomeV2DayDetail
    let onClose: () -> Void
    let onEditEntry: (BodyMetrics) -> Void
    let onLogWeight: (Date) -> Void
    let onAddPhoto: (BodyMetrics) -> Void
    let onOpenPhoto: (BodyMetrics) -> Void
    var now = Date()

    private let calendar = Calendar.current
    @State private var width: CGFloat = 0

    private enum Layout {
        static let dayTile: CGFloat = 36
        static let dayRadius: CGFloat = 10
        static let dot: CGFloat = 3
        static let photoShape: CGFloat = 0.85
        static let tallestPhoto: CGFloat = 460
        static let photoRadius: CGFloat = 20
        static let noPhoto: CGFloat = 116
        static let plainRow: CGFloat = 48
        static let sourcedRow: CGFloat = 58
        static let headlineTop: CGFloat = 88
        static let headlineSize: CGFloat = 31
    }

    private var week: [Date] { HomeV2WeekStrip.days(containing: selectedDay, calendar: calendar) }
    private var daysWithEntries: Set<Date> { Set(bodyMetrics.map { calendar.startOfDay(for: $0.date) }) }
    private var isFutureDay: Bool { calendar.startOfDay(for: selectedDay) > calendar.startOfDay(for: now) }

    var body: some View {
        let day = detail(selectedDay)
        let isGap = day.metric == nil && day.rows.isEmpty && !isFutureDay
        VStack(spacing: 0) {
            HomeV2ScreenHeader(
                title: HomeV2ContextCopy.monthTitle(for: selectedDay, now: now, calendar: calendar),
                titleIdentifier: "home_v2_context"
            ) {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: "Back to Today", identifier: "home_v2_context_close", action: onClose
                )
            } trailing: {
                EmptyView()
            }
            weekStrip
            if isFutureDay {
                notHereYet
            } else {
                ScrollView {
                    content(day, isGap: isGap)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.width
                        } action: { measured in
                            width = measured
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer(day)
        }
        .readerWidth(.form)
        .background {
            HomeV2Tokens.Colors.canvas
                .overlay {
                    if isGap { SetupBackdrop(picture: .formLow) }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - The week

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(week, id: \.self) { date in
                dayCell(date)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.row)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                shiftWeek(by: value.translation.width < 0 ? 7 : -7)
            }
        )
    }

    private func dayCell(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDay)
        let hasEntry = daysWithEntries.contains(calendar.startOfDay(for: date))
        let dayNumber = calendar.component(.day, from: date)

        return Button {
            selectedDay = date
            HapticManager.shared.selection()
        } label: {
            VStack(spacing: HomeV2Tokens.Space.tight / 2) {
                Text(HomeV2WeekStrip.weekdayLetter(for: date, calendar: calendar))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                Text("\(dayNumber)")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .body)
                    .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ctaInk : HomeV2Tokens.Colors.ink)
                    .frame(width: Layout.dayTile, height: Layout.dayTile)
                    .background(
                        isSelected ? HomeV2Tokens.Colors.ctaFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: Layout.dayRadius, style: .continuous)
                    )
                Circle()
                    .fill(hasEntry && !isSelected ? HomeV2Tokens.Colors.tertiary : Color.clear)
                    .frame(width: Layout.dot, height: Layout.dot)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.vertical, HomeV2Tokens.Space.tight)
            .frame(minWidth: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HomeV2ContextCopy.dayFormatter.string(from: date))
        .accessibilityValue(hasEntry ? "Has an entry" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("home_v2_context_day_\(dayNumber)")
    }

    private func shiftWeek(by days: Int) {
        guard let next = calendar.date(byAdding: .day, value: days, to: selectedDay) else { return }
        selectedDay = next
        HapticManager.shared.selection()
    }

    // MARK: - The day

    @ViewBuilder
    private func content(_ day: HomeV2DayDetail, isGap: Bool) -> some View {
        if isGap {
            SetupHeadline(title: HomeV2ContextCopy.nothingLogged, size: Layout.headlineSize)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, Layout.headlineTop)
                .accessibilityIdentifier("home_v2_context_empty")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                photo(day)
                ForEach(day.rows) { row in
                    entry(row)
                }
                if let note = day.note {
                    Text(note)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, HomeV2Tokens.Space.row)
                        .accessibilityIdentifier("home_v2_context_note")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.tight)
        }
    }

    @ViewBuilder
    private func photo(_ day: HomeV2DayDetail) -> some View {
        let side = max(0, width - HomeV2Tokens.Space.inset * 2)
        if let photoURL = day.photoURL, let metric = day.metric {
            if side > 0 {
                Button {
                    onOpenPhoto(metric)
                } label: {
                    SubjectPlateView(
                        urlString: photoURL,
                        size: CGSize(width: side, height: min(side * Layout.photoShape, Layout.tallestPhoto))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Layout.photoRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.bottom, HomeV2Tokens.Space.row)
                .accessibilityLabel("Progress photo")
                .accessibilityHint("Opens the photo")
                .accessibilityIdentifier("home_v2_context_photo")
            }
        } else if let metric = day.metric {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    noPhoto
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    addOne(metric)
                }
                VStack(alignment: .leading, spacing: 0) {
                    noPhoto
                    addOne(metric)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, HomeV2Tokens.Space.inset)
            .padding(.trailing, HomeV2Tokens.Space.compact)
            .frame(minHeight: Layout.noPhoto)
            .background(
                HomeV2Tokens.Colors.elevated, in: RoundedRectangle(cornerRadius: Layout.photoRadius, style: .continuous)
            )
            .padding(.bottom, HomeV2Tokens.Space.row)
        }
    }

    private var noPhoto: some View {
        Text(HomeV2ContextCopy.noPhoto)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
    }

    private func addOne(_ metric: BodyMetrics) -> some View {
        HomeV2SmallButton(title: HomeV2ContextCopy.addOne, style: .quiet, identifier: "home_v2_context_add_photo") {
            onAddPhoto(metric)
        }
        .accessibilityLabel("Add a photo for this day")
    }

    /// Weight and body fat say where they came from; the rest say it to VoiceOver only.
    private func entry(_ row: HomeV2DayEntryRow) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                if row.showsSource {
                    Text(row.subline)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeV2NumberWithUnit(text: row.value)
                .fixedSize()
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
        .frame(maxWidth: .infinity, minHeight: row.showsSource ? Layout.sourcedRow : Layout.plainRow, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label), \(row.subline), \(row.value)")
        .accessibilityIdentifier("home_v2_context_row_\(row.id)")
    }

    private var notHereYet: some View {
        SetupQuestion(
            title: HomeV2ContextCopy.notHereYet,
            detail: HomeV2ContextCopy.notHereYetDetail(selectedDay, now: now, calendar: calendar),
            top: Layout.headlineTop + Layout.headlineSize
        )
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityIdentifier("home_v2_context_ahead")
    }

    @ViewBuilder
    private func footer(_ day: HomeV2DayDetail) -> some View {
        if isFutureDay {
            HomeV2YouFooter(
                main: SetupAction(title: HomeV2ContextCopy.backToToday, identifier: "home_v2_context_today") {
                    selectedDay = now
                    HapticManager.shared.selection()
                },
                isMainQuiet: true
            )
        } else if let metric = day.metric {
            HomeV2YouFooter(
                main: SetupAction(title: HomeV2ContextCopy.editEntry, identifier: "home_v2_edit_entry") { onEditEntry(metric) }
            )
        } else {
            HomeV2YouFooter(
                main: SetupAction(title: HomeV2Copy.logWeight, identifier: "home_v2_log_weight_day") { onLogWeight(selectedDay) }
            )
        }
    }
}
