//
// CheckInParts.swift
// LogYourBody
//
import SwiftUI

/// Sizes for the Check-in sheet that are not shared with Today.
enum CheckInLayout {
    static let chartHeight: CGFloat = 128
    static let keyHeight: CGFloat = 60
    static let keyGlyph: CGFloat = 28
    static let doseBarsHeight: CGFloat = 200
    static let doseBarRadius: CGFloat = 4
    static let doseBarSpacing: CGFloat = 8
    static let dimmedDose: Double = 0.35
    static let caretWidth: CGFloat = 3
    static let caretHeightRatio: CGFloat = 0.78
    static let numberTop: CGFloat = 16
    static let headingSize: CGFloat = 28
    static let calendarCell: CGFloat = 48
    static let loggedDot: CGFloat = 4
    static let photoStageRatio: CGFloat = 353.0 / 462.0
    static let photoTileRatio: CGFloat = 172.0 / 216.0
    static let photoRadius: CGFloat = 22
    static let photoBarHeight: CGFloat = 3
    static let photoDimmed: Double = 0.62
    static let photoThumbnailSide: CGFloat = 600

    /// Maximum text cannot share seven equal date cells without turning labels
    /// into ellipses, so the month becomes a vertical list of full dates.
    static func usesStackedCalendar(_ size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize
    }

    /// The main button's capsule sits 44 above the screen edge; the bottom safe
    /// area (34) and half the touch padding ((44 - 32) / 2) make up the rest.
    static var actionBottom: CGFloat {
        let touchPadding = (JovieTokens.minimumHitTarget - JovieTokens.actionControlHeight) / 2
        return max(HomeV2Tokens.MainAction.bottom - HomeV2Tokens.Composer.bottomInset - touchPadding, 0)
    }
}

struct CheckInHeaderModel: Equatable {
    var title: String
    var titleIdentifier: String
    var date: Date
    var isToday: Bool
    var dateIdentifier: String
    var canClose: Bool
}

/// Close at left, the day centered, the date tile at right.
struct CheckInHeader: View {
    let model: CheckInHeaderModel
    let onClose: () -> Void
    let onDate: () -> Void

    var body: some View {
        ZStack {
            Text(model.title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .headline)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, JovieTokens.minimumHitTarget + HomeV2Tokens.Space.tight)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(model.titleIdentifier)
            HStack(spacing: 0) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: HomeV2Tokens.Header.glyph - 2, weight: .regular))
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!model.canClose)
                .accessibilityLabel(CheckInCopy.close)
                .accessibilityIdentifier("checkin_close")
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Button(action: onDate) {
                    HomeV2DateTile(date: model.date, style: model.isToday ? .highlighted : .quiet)
                        .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!model.canClose)
                .accessibilityLabel(CheckInCopy.chooseDay)
                .accessibilityValue(HomeV2DateTileText.parts(for: model.date).spoken)
                .accessibilityIdentifier(model.dateIdentifier)
            }
        }
        .frame(minHeight: HomeV2Tokens.Header.height)
        .padding(.horizontal, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
    }
}

struct CheckInNumberModel: Equatable {
    var text: String
    var placeholder: String
    var unit: String
    var size: CGFloat
    var accent: Color
    var showsCaret: Bool
    var label: String
    var identifier: String
    var spokenValue: String
    var unitIdentifier: String?
}

/// The big number with a caret in the metric color while the keypad is up.
/// The unit sits after it in third gray; for weight it switches lb and kg.
struct CheckInBigNumber: View {
    let model: CheckInNumberModel
    var onUnit: (() -> Void)?
    var onAdjust: ((Int) -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
            value
            unit
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var value: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(model.text.isEmpty ? model.placeholder : model.text)
                .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: model.size).weight(.semibold))
                .monospacedDigit()
                .kerning(-model.size * 0.03)
                .foregroundStyle(model.text.isEmpty ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.ink)
            if model.showsCaret {
                CheckInCaret(color: model.accent, height: model.size * CheckInLayout.caretHeightRatio)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.label)
        .accessibilityValue(model.spokenValue)
        .accessibilityIdentifier(model.identifier)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onAdjust?(1)
            case .decrement: onAdjust?(-1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder private var unit: some View {
        let text = Text(model.unit)
            .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: model.size * HomeV2Tokens.TypeSize.bigNumberUnitRatio))
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        if let onUnit, let identifier = model.unitIdentifier {
            Button(action: onUnit) {
                text
                    .padding(.vertical, HomeV2Tokens.Space.tight)
                    .padding(.horizontal, HomeV2Tokens.Space.tight / 2)
                    .frame(minWidth: JovieTokens.minimumHitTarget, minHeight: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CheckInCopy.changeUnit)
            .accessibilityValue(model.unit)
            .accessibilityIdentifier(identifier)
        } else {
            text.accessibilityHidden(true)
        }
    }
}

/// A steady caret under Reduce Motion, a slow blink otherwise.
private struct CheckInCaret: View {
    let color: Color
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDim = false

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: CheckInLayout.caretWidth, height: height)
            .alignmentGuide(.firstTextBaseline) { dimensions in dimensions.height * 0.94 }
            .opacity(isDim ? 0.15 : 1)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                    isDim = true
                }
            }
            .onChange(of: reduceMotion) { _, reduce in
                if reduce { isDim = false }
            }
    }
}

struct CheckInCaptionModel: Equatable {
    var text: String
    var identifier: String
    var isButton = false
    var label: String?
    var value: String?
}

/// The line under the number. Messages replace it in place, so nothing moves.
struct CheckInCaption: View {
    let model: CheckInCaptionModel
    var onTap: (() -> Void)?

    var body: some View {
        if model.isButton, let onTap {
            Button(action: onTap) {
                text.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.label ?? model.text)
            .accessibilityValue(model.value ?? "")
            .accessibilityIdentifier(model.identifier)
        } else {
            text
                .accessibilityLabel(model.label ?? model.text)
                .accessibilityIdentifier(model.identifier)
        }
    }

    private var text: some View {
        Text(model.text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
    }
}

/// The numeric keypad: 1-9, a decimal point, 0 and delete.
struct CheckInKeypad: View {
    var allowsDecimal = true
    let onPress: (CheckInKey) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(CheckInKey.rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(CheckInKey.rows[row], id: \.self) { key in
                        keyButton(key)
                    }
                }
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func keyButton(_ key: CheckInKey) -> some View {
        Button {
            onPress(key)
        } label: {
            glyph(key)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .frame(maxWidth: .infinity, minHeight: CheckInLayout.keyHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(key == .decimal && !allowsDecimal)
        .opacity(key == .decimal && !allowsDecimal ? 0 : 1)
        .accessibilityLabel(key.spokenLabel)
        .accessibilityIdentifier(key.identifier)
    }

    @ViewBuilder private func glyph(_ key: CheckInKey) -> some View {
        switch key {
        case .digit(let value):
            Text(String(value))
                .scaledSystemFont(size: CheckInLayout.keyGlyph, relativeTo: .title2)
                .monospacedDigit()
        case .decimal:
            Text(verbatim: ".")
                .scaledSystemFont(size: CheckInLayout.keyGlyph, relativeTo: .title2)
        case .delete:
            Image(systemName: "delete.left")
                .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
        }
    }
}

struct CheckInActionModel: Equatable {
    var title: String
    var isEnabled: Bool
    var isBusy: Bool
    var identifier: String
    /// What the button reads while it works. "Saving" unless there is a count to give.
    var busyTitle = CheckInCopy.saving
    var quiet: Quiet?

    /// A second choice in words, bottom left.
    struct Quiet: Equatable {
        var title: String
        var identifier: String
    }
}

/// The main button, bottom right: 20 from the side, 44 from the bottom.
struct CheckInActionBar: View {
    let model: CheckInActionModel
    let action: () -> Void
    var onQuiet: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            if let quiet = model.quiet {
                SetupQuietButton(action: SetupAction(title: quiet.title, identifier: quiet.identifier, action: onQuiet))
            }
            Spacer(minLength: HomeV2Tokens.Space.inset)
            HomeV2SmallButton(
                title: model.isBusy ? model.busyTitle : model.title,
                isBusy: model.isBusy,
                isEnabled: model.isEnabled && !model.isBusy,
                identifier: model.identifier,
                action: action
            )
            .keyboardShortcut(.defaultAction)
            .accessibilityValue(model.isBusy ? CheckInCopy.saving : "")
            // One line at every size: "Save for Dec 16" still fits at this cap.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.MainAction.trailing)
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, CheckInLayout.actionBottom)
        .background(HomeV2Tokens.Colors.canvas)
    }
}
