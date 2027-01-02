import SwiftUI

enum ChatHistoryAccess: Equatable {
    case loading
    case ready
    case deleting
    case reloadRequired
    case unavailable
}

struct ChatRecoveryPresentation: Equatable {
    enum Kind: Equatable {
        case pending
        case warning
    }

    var message: String? {
        didSet { kind = .warning }
    }
    private(set) var kind: Kind = .warning

    mutating func restore(_ recovery: ChatHistoryRecovery?) {
        message = recovery?.errorMessage
        kind = recovery?.shouldReload == true ? .pending : .warning
    }
}

struct ChatMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case assistant
        case user
    }

    typealias Delivery = ChatHistoryDelivery

    var id: String
    let role: Role
    var text: String
    let clientMessageId: String?
    let replyToClientMessageId: String?
    var delivery: Delivery
    var askedAt: Date?

    init(
        id: String = UUID().uuidString,
        role: Role,
        text: String,
        clientMessageId: String? = nil,
        replyToClientMessageId: String? = nil,
        delivery: Delivery = .complete,
        askedAt: Date? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.clientMessageId = clientMessageId
        self.replyToClientMessageId = replyToClientMessageId
        self.delivery = delivery
        self.askedAt = askedAt
    }
}

/// Chat input and unconfirmed sends belong to the authenticated session, not the mounted Ask view.
@MainActor
struct AccountSessionChatDraft {
    struct Values {
        var draft = ""
        var interruptedTurn: ChatInterruptedTurn?
    }

    private var owner: AuthManager.ProfileSessionOwnership?
    private var values = Values()

    static func binding(
        storage: Binding<Self>,
        owner: AuthManager.ProfileSessionOwnership?,
        isCurrent: @escaping () -> Bool
    ) -> Binding<Values> {
        Binding(
            get: {
                guard let owner, isCurrent(), storage.wrappedValue.owner == owner else { return Values() }
                return storage.wrappedValue.values
            },
            set: { value in
                // An old field/voice callback must never adopt the replacement account's session.
                guard let owner, isCurrent() else { return }
                storage.wrappedValue = Self(owner: owner, values: value)
            }
        )
    }
}

/// Records the last few chat send and conversation-load events for UI tests.
/// The launch-quality chat-root check once saw a delivered prompt tap leave the
/// welcome state untouched (run 38328287365). `send` silently returns while a
/// load or reply is in flight, so this exposes which path ran. It is empty
/// outside the UI-test chat fixture, so VoiceOver never reads it.
struct ChatSendProbe {
    private static let isEnabled = ProcessInfo.processInfo.arguments.contains("-lybUITestChatFirstFixture")
    private(set) var events: [String] = []

    mutating func record(_ event: String) {
        guard Self.isEnabled else { return }
        events = Array((events + [event]).suffix(8))
    }

    var accessibilityValue: String {
        Self.isEnabled ? events.joined(separator: ",") : ""
    }
}

/// Uses the text's intrinsic height for a compact dock, while respecting the
/// finite space offered by a parent above the keyboard. The first child only
/// measures text; the second is the visible scrolling explanation.
struct ChatRecoveryMessageLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
        guard width != 0, proposal.height != 0 else { return .zero }
        let textSize = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let availableHeight = proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil } ?? textSize.height
        return CGSize(width: width ?? textSize.width, height: min(textSize.height, availableHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return }
        subviews[1].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}
