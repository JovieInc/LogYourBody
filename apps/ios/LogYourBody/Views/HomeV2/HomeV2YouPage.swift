//
// HomeV2YouPage.swift
// LogYourBody
//
import SwiftUI

enum HomeV2YouPageCopy {
    static let back = "Back"
    static let close = "Close"
    static let tryAgain = "Try again"
    static let checkConnection = "Check your connection, then try again."
    static let keepIt = "Keep it"
    static let notNow = "Not now"
    static let save = "Save"
}

/// Back in a stack, or closed when the page is a sheet.
enum HomeV2YouPageLeave {
    case back
    case close
}

/// Where the content sits when it is shorter than the page.
enum HomeV2YouPagePlacement {
    case top
    case center
    case bottom

    var alignment: Alignment {
        switch self {
        case .top: .topLeading
        case .center: .center
        case .bottom: .bottomLeading
        }
    }
}

/// What lies behind the page.
enum HomeV2YouPageBackdrop: Equatable {
    case weave
    case picture(SetupBackdrop.Picture)
    /// The same shape coming in from the other side.
    case mirrored(SetupBackdrop.Picture)
    /// The lit training room, darker toward the words.
    case room
    case window
    case plain
    /// Plain, for a sheet someone types in.
    case drawer
}

/// A page behind Your page: back and a small title on top, its rows, and the
/// main button bottom right.
struct HomeV2YouPage<Trailing: View, Content: View, Footer: View>: View {
    let title: String
    var leave = HomeV2YouPageLeave.back
    var leaveIdentifier = "home_v2_you_back"
    var placement = HomeV2YouPagePlacement.top
    var backdrop = HomeV2YouPageBackdrop.weave
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dismiss) private var dismiss
    @State private var viewport: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: title) {
                HomeV2HeaderIconButton(
                    systemImage: leave == .back ? "arrow.left" : "xmark",
                    label: leave == .back ? HomeV2YouPageCopy.back : HomeV2YouPageCopy.close,
                    identifier: leaveIdentifier
                ) { dismiss() }
            } trailing: {
                trailing()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0, content: content)
                    .frame(maxWidth: .infinity, minHeight: placement == .top ? nil : viewport, alignment: placement.alignment)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                viewport = height
            }
            footer()
        }
        .readerWidth()
        .background { behind }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var behind: some View {
        switch backdrop {
        case .weave:
            HomeV2WeaveBackdrop()
        case .picture(let picture):
            shape(picture)
        case .mirrored(let picture):
            shape(picture, isMirrored: true)
        case .room:
            HomeV2RoomBackdrop()
        case .window:
            HomeV2RoomBackdrop(image: "QuietWindow")
        case .plain:
            HomeV2Tokens.Colors.canvas.ignoresSafeArea()
        case .drawer:
            HomeV2Tokens.Colors.elevated.ignoresSafeArea()
        }
    }

    private func shape(_ picture: SetupBackdrop.Picture, isMirrored: Bool = false) -> some View {
        SetupBackdrop(
            picture: picture, isMirrored: isMirrored, fadesUnderWords: placement == .bottom && picture == .formSide
        )
            .background(HomeV2Tokens.Colors.canvas)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension HomeV2YouPage where Trailing == EmptyView {
    init(
        title: String, leave: HomeV2YouPageLeave = .back, leaveIdentifier: String = "home_v2_you_back",
        placement: HomeV2YouPagePlacement = .top,
        backdrop: HomeV2YouPageBackdrop = .weave,
        @ViewBuilder content: @escaping () -> Content, @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(
            title: title, leave: leave, leaveIdentifier: leaveIdentifier, placement: placement,
            backdrop: backdrop, trailing: { EmptyView() }, content: content, footer: footer
        )
    }
}

extension HomeV2YouPage where Trailing == EmptyView, Footer == EmptyView {
    init(
        title: String, leave: HomeV2YouPageLeave = .back, leaveIdentifier: String = "home_v2_you_back",
        placement: HomeV2YouPagePlacement = .top,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title, leave: leave, leaveIdentifier: leaveIdentifier, placement: placement,
            trailing: { EmptyView() }, content: content, footer: { EmptyView() }
        )
    }
}

/// What a page is about, large and on the left, with a line under it when it helps.
struct HomeV2YouHeadline: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            Text(title)
                .font(HomeV2Tokens.Editor.display(size: SetupLayout.questionSize, weight: .medium, relativeTo: .title))
                .kerning(-SetupLayout.questionSize * 0.02)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: HomeV2YouLayout.headlineWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, SetupLayout.questionTop)
    }
}

/// A row with a glyph, a name and a gray line under it.
struct HomeV2YouDetailRow<Trailing: View>: View {
    let title: String
    var detail: String?
    let systemImage: String
    var isQuiet = false
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HomeV2Tokens.Space.tight))
            : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
        layout {
            words
            trailing()
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
        .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.detailRowHeight, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .contentShape(Rectangle())
    }

    private var words: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Image(systemName: systemImage)
                .font(.system(size: HomeV2Tokens.TypeSize.lead, weight: .regular))
                .foregroundStyle(isQuiet ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.secondary)
                .frame(width: HomeV2Tokens.Space.margin)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(isQuiet ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.ink)
                if let detail {
                    Text(detail)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct HomeV2YouChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: HomeV2Tokens.TypeSize.caption, weight: .semibold))
            .foregroundStyle(HomeV2Tokens.Colors.quiet)
            .accessibilityHidden(true)
    }
}

/// Something didn't load: what, what to do about it, and the button that does it.
struct HomeV2YouProblem: View {
    let title: String
    var detail = HomeV2YouPageCopy.checkConnection
    var button = HomeV2YouPageCopy.tryAgain
    let identifier: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.compact) {
            SetupQuestion(title: title, detail: detail, top: 0)
            HomeV2SmallButton(title: button, identifier: identifier, action: action)
        }
        .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
    }
}

/// A gray bar where a line of words will be.
struct HomeV2YouBone: View {
    var width: CGFloat?
    var height: CGFloat = HomeV2Tokens.Space.row

    var body: some View {
        Capsule()
            .fill(HomeV2Tokens.Colors.composer)
            .frame(width: width, height: height)
    }
}

/// Lines of a document on their way in, fading toward the bottom.
struct HomeV2YouBones<Lines: View>: View {
    let label: String
    @ViewBuilder let lines: () -> Lines

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row, content: lines)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .mask { LinearGradient(colors: [.black, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The main button bottom right, with a second button or quiet words on the left.
struct HomeV2YouFooter: View {
    var second: SetupAction?
    let main: SetupAction
    var isBusy = false
    /// For a page whose button leads out of the app.
    var isMainQuiet = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                secondButton
                Spacer(minLength: HomeV2Tokens.Space.tight)
                mainButton
            }
            VStack(alignment: .trailing, spacing: 0) {
                secondButton
                mainButton
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, HomeV2Tokens.MainAction.trailing)
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, CheckInLayout.actionBottom)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var secondButton: some View {
        if let second {
            HomeV2SmallButton(
                title: second.title, style: .quiet, isEnabled: second.isEnabled, identifier: second.identifier,
                action: second.action
            )
        }
    }

    private var mainButton: some View {
        HomeV2SmallButton(
            title: main.title, isBusy: isBusy, style: isMainQuiet ? .quiet : .primary,
            isEnabled: main.isEnabled && !isBusy, identifier: main.identifier, action: main.action
        )
    }
}
