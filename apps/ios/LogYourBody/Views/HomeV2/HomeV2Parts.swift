//
// HomeV2Parts.swift
// LogYourBody
//
import SwiftUI

// Shared parts for the approved Today and Check-in screens (LYB-433). Sizes
// come from the approved drawings at 393 x 852 and live in `HomeV2Tokens`.

/// The top bar: 52 high, a leading control, an optional centered title and
/// trailing controls, on the page margin.
struct HomeV2ScreenHeader<Leading: View, Trailing: View>: View {
    var title: String?
    var titleIdentifier = ""
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        ZStack {
            if let title {
                Text(title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .headline)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, JovieTokens.minimumHitTarget * 2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(titleIdentifier)
            }
            HStack(spacing: 0) {
                leading()
                Spacer(minLength: HomeV2Tokens.Space.tight)
                HStack(spacing: HomeV2Tokens.Space.tight) {
                    trailing()
                }
            }
        }
        .frame(minHeight: HomeV2Tokens.Header.height)
        .padding(.horizontal, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
    }
}

/// The large page title under the header ("Today").
struct HomeV2PageTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(HomeV2Tokens.Editor.display(size: HomeV2Tokens.TypeSize.pageTitle, weight: .medium, relativeTo: .largeTitle))
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .lineSpacing(HomeV2Tokens.TypeSize.pageTitleLine - HomeV2Tokens.TypeSize.pageTitle)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A glyph button for the header with a 44 point touch area.
struct HomeV2HeaderIconButton: View {
    let systemImage: String
    let label: String
    let identifier: String
    let action: () -> Void
    @Environment(\.hitTarget) private var hitTarget

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .frame(width: hitTarget, height: hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// A status glyph in the header that is not a button (the crossed-out cloud).
struct HomeV2HeaderStatusIcon: View {
    let systemImage: String
    let label: String
    let identifier: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }
}

/// The person's photo at the top left: 30 round, 44 touch area.
struct HomeV2ProfileButton: View {
    let image: UIImage?
    let initials: String
    var label = HomeV2PartsCopy.profileAndSettings
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            avatar
                .frame(width: HomeV2Tokens.Header.avatar, height: HomeV2Tokens.Header.avatar)
                .clipShape(Circle())
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var avatar: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            Text(initials)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HomeV2Tokens.Colors.composer)
        }
    }
}

/// A day as a small tile: 34 square, radius 9, day number over the month.
struct HomeV2DateTile: View {
    enum Style: Equatable {
        /// The day being edited is today: light tile, dark ink.
        case highlighted
        /// Any other day, and dates beside a value.
        case quiet
    }

    let date: Date
    var style: Style = .quiet
    var calendar: Calendar = .current
    var locale: Locale = .current

    var body: some View {
        let parts = HomeV2DateTileText.parts(for: date, calendar: calendar, locale: locale)
        VStack(spacing: 0) {
            Text(parts.day)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
            Text(parts.month)
                .font(.system(size: 9, weight: .regular))
                .foregroundStyle(style == .highlighted ? HomeV2Tokens.Colors.ctaInk.opacity(0.7) : HomeV2Tokens.Colors.tertiary)
        }
        .foregroundStyle(style == .highlighted ? HomeV2Tokens.Colors.ctaInk : HomeV2Tokens.Colors.ink)
        .frame(width: HomeV2Tokens.DateTile.side, height: HomeV2Tokens.DateTile.side)
        .background(
            style == .highlighted ? HomeV2Tokens.Colors.ctaFill : HomeV2Tokens.Colors.composer,
            in: RoundedRectangle(cornerRadius: HomeV2Tokens.DateTile.radius, style: .continuous)
        )
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.spoken)
    }
}

enum HomeV2DateTileText {
    struct Parts: Equatable {
        let day: String
        let month: String
        let spoken: String
    }

    static func parts(for date: Date, calendar: Calendar = .current, locale: Locale = .current) -> Parts {
        let day = calendar.component(.day, from: date)
        let base = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let month = date.formatted(base.month(.abbreviated))
        let spoken = date.formatted(base.month(.wide).day())
        return Parts(day: String(day), month: month, spoken: spoken)
    }
}

/// The small button: 32 high (28 inside the composer) and as wide as its words,
/// with a 44 point touch area. Matches the locked ActionButton atom.
struct HomeV2SmallButton: View {
    enum Style: Equatable {
        case primary
        case quiet
        /// Quiet, with red words: it takes something away.
        case destructive
    }

    enum Size: Equatable {
        case regular
        case inComposer

        var height: CGFloat {
            switch self {
            case .regular: JovieTokens.actionControlHeight
            case .inComposer: HomeV2Tokens.Composer.buttonHeight
            }
        }
    }

    let title: String
    var systemImage: String?
    var isBusy = false
    var style: Style = .primary
    var size: Size = .regular
    var isEnabled = true
    let identifier: String
    let action: () -> Void
    @Environment(\.hitTarget) private var hitTarget

    var body: some View {
        Button(action: action) {
            words
                .scaledSystemFont(
                    size: HomeV2Tokens.TypeSize.body,
                    weight: JovieTokens.actionLabelWeight,
                    relativeTo: .subheadline
                )
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(ink)
                .padding(.horizontal, size == .regular ? HomeV2Tokens.Space.compact + 4 : HomeV2Tokens.Space.compact)
                .frame(minHeight: size.height)
                .background(fill, in: Capsule())
                .frame(minHeight: hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var words: some View {
        if isBusy {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                ProgressView().controlSize(.mini).tint(HomeV2Tokens.Colors.tertiary).accessibilityHidden(true)
                Text(title)
            }
        } else if let systemImage {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                Image(systemName: systemImage).accessibilityHidden(true)
                Text(title)
            }
        } else {
            Text(title)
        }
    }

    private var fill: Color {
        guard isEnabled else { return HomeV2Tokens.Colors.composer }
        switch style {
        case .primary: return HomeV2Tokens.Colors.ctaFill
        case .quiet, .destructive: return HomeV2Tokens.Colors.floating
        }
    }

    private var ink: Color {
        guard isEnabled else { return HomeV2Tokens.Colors.tertiary }
        switch style {
        case .primary: return HomeV2Tokens.Colors.ctaInk
        case .quiet: return HomeV2Tokens.Colors.ink
        case .destructive: return HomeV2Tokens.Colors.redInk
        }
    }
}

/// Text tabs in equal cells; the chosen one sits on a quiet pill. When the
/// widest label cannot fit its equal cell at the current text size, the tabs
/// keep their full labels in a scrolling row that keeps the chosen tab in view.
struct HomeV2Tabs<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID
        let title: String
        let identifier: String
    }

    let items: [Item]
    @Binding var selection: ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill
    @Environment(\.hitTarget) private var hitTarget

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HomeV2EqualCells {
                ForEach(items) { item in
                    tab(item)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            scrollingRow
        }
    }

    private var scrollingRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        tab(item)
                            .fixedSize()
                            .id(item.id)
                    }
                }
                .padding(.horizontal, HomeV2Tokens.Space.inset)
            }
            .onAppear {
                proxy.scrollTo(selection, anchor: .center)
            }
            .onChange(of: selection) { _, chosen in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: JovieTokens.subtleDuration)) {
                    proxy.scrollTo(chosen, anchor: .center)
                }
            }
        }
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item.id == selection
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: JovieTokens.subtleDuration)) {
                selection = item.id
            }
        } label: {
            HomeV2TabLabel(title: item.title, isSelected: isSelected)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.actionControlHeight)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(HomeV2Tokens.Colors.composer)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .frame(minHeight: hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(item.identifier)
    }
}

/// One tab's text at its full width; it never shrinks or truncates.
struct HomeV2TabLabel: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        Text(title)
            .scaledSystemFont(
                size: HomeV2Tokens.TypeSize.body,
                weight: isSelected ? .medium : .regular,
                relativeTo: .subheadline
            )
            .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
            .lineLimit(1)
            .padding(.horizontal, HomeV2Tokens.Space.tight)
    }
}

/// Equal-width cells across the proposed width. Its ideal width is the widest
/// cell times the count, so a `ViewThatFits` falls back as soon as any cell
/// would be narrower than its content.
struct HomeV2EqualCells: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let widest = ideals.map(\.width).max() ?? 0
        let height = ideals.map(\.height).max() ?? 0
        let proposed = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        return CGSize(width: proposed ?? widest * CGFloat(subviews.count), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let cell = bounds.width / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + cell * CGFloat(index), y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: cell, height: bounds.height)
            )
        }
    }
}

/// A metric row: 52 high, name on the left, value and a small trend on the
/// right. At accessibility text sizes the value moves under the name.
struct HomeV2MetricRow<Trailing: View>: View {
    let title: String
    let identifier: String
    var action: (() -> Void)?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if let action {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
        } else {
            content
                .accessibilityIdentifier(identifier)
        }
    }

    private var content: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                titleText
                Spacer(minLength: HomeV2Tokens.Space.tight)
                trailing()
            }
            VStack(alignment: .leading, spacing: 2) {
                titleText
                trailing()
            }
            .padding(.vertical, HomeV2Tokens.Space.tight)
        }
        .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeight, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleText: some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A row's value with its unit in third gray and, when there is history, the
/// sparkline after it.
struct HomeV2RowValue: View {
    let value: String
    var unit: String?
    var sparkline: HomeV2TrendLineModel?

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                    .monospacedDigit()
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                if let unit, !unit.isEmpty {
                    Text(unit)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                }
            }
            .lineLimit(1)
            if let sparkline, !sparkline.isEmpty {
                HomeV2Sparkline(model: sparkline)
            }
        }
    }
}

/// The big number: Inter Tight semibold, proportional digits at rest so a 1
/// sits on the margin, tabular only while scrubbing, unit in third gray.
struct HomeV2BigNumber: View {
    let value: String
    let unit: String
    var size: CGFloat = HomeV2Tokens.TypeSize.bigNumberBodyFat
    var spokenValue: String?
    var usesTabularDigits = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
            Text(value)
                .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: size).weight(.semibold))
                .kerning(-size * 0.03)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .modifier(HomeV2TabularDigits(isEnabled: usesTabularDigits))
            Text(unit)
                .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: size * HomeV2Tokens.TypeSize.bigNumberUnitRatio))
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenValue ?? "\(value) \(unit)")
    }
}

private struct HomeV2TabularDigits: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.monospacedDigit().contentTransition(.numericText())
        } else {
            content
        }
    }
}
