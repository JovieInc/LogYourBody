//
// HomeV2ReminderPage.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum HomeV2ReminderCopy {
    static let title = "Remind me if I haven’t weighed in by"
    @MainActor static var asksNext: String { "Your \(UIDevice.current.localizedModel) asks to allow notifications next." }
    static let notSaved = "Your reminder didn’t save. Try again."
    static let proceed = "Continue"
    static let close = "Close"
    static let time = "Reminder time"
    static let offTitle = "Notifications are off"
    static let offDetail = "Turn on Allow Notifications in Settings, and your reminder will work."
    static let openSettings = "Open Settings"
}

/// Pick the time, then iOS asks to allow notifications. Turning it down ends here too.
struct HomeV2ReminderPage: View {
    /// True once the reminder is on.
    let onFinish: (Bool) -> Void
    @State private var time: Date
    @State private var isSaving = false
    @State private var didFail = false
    @State private var showsOff = false

    init(suggestedTime: Date, onFinish: @escaping (Bool) -> Void) {
        self.onFinish = onFinish
        _time = State(initialValue: suggestedTime)
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2ReminderCopy.close, identifier: "daily_reminder_skip_button"
                ) { onFinish(false) }
            } trailing: {
                EmptyView()
            }
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: HomeV2Tokens.Space.margin) {
                        SetupQuestion(title: HomeV2ReminderCopy.title, top: 0)
                            .frame(maxWidth: HomeV2ReminderLayout.titleWidth)
                        HomeV2TimeWheel(time: $time)
                            .frame(maxWidth: HomeV2ReminderLayout.wheelWidth)
                            .frame(height: HomeV2ReminderLayout.wheelHeight)
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer
        }
        .readerWidth(.form)
        .background { backdrop }
        .preferredColorScheme(.dark)
        .worldClassScreen(.dailyReminder)
        .task { await NotificationManager.shared.refreshAuthorizationStatus() }
        .modifier(HomeV2NotificationsOffDrawer(isPresented: $showsOff, onAllowed: save) { onFinish(false) })
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.compact) {
                footnote.frame(width: HomeV2ReminderLayout.footnoteWidth, alignment: .leading)
                Spacer(minLength: 0)
                proceed
            }
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                footnote
                proceed.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.vertical, HomeV2Tokens.Space.tight)
    }

    private var footnote: some View {
        Text(didFail ? HomeV2ReminderCopy.notSaved : HomeV2ReminderCopy.asksNext)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("daily_reminder_footnote")
    }

    private var proceed: some View {
        HomeV2SmallButton(
            title: HomeV2ReminderCopy.proceed, isBusy: isSaving, isEnabled: !isSaving,
            identifier: "daily_reminder_enable_button", action: save
        )
    }

    private var backdrop: some View {
        ZStack {
            HomeV2Tokens.Colors.canvas
            Color.clear
                .overlay { Image("QuietWindow").resizable().scaledToFill() }
                .clipped()
                .opacity(HomeV2ReminderLayout.photoOpacity)
            LinearGradient(
                colors: [HomeV2Tokens.Colors.canvas.opacity(0), HomeV2Tokens.Colors.canvas],
                startPoint: .center, endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        didFail = false
        Task {
            let notifications = NotificationManager.shared
            let wasOff = notifications.authorizationStatus == .denied
            let isOn = await notifications.requestDailyWeighInReminder(at: time)
            isSaving = false
            if isOn {
                onFinish(true)
            } else if notifications.authorizationStatus != .denied {
                didFail = true
            } else if wasOff {
                // iOS asks only once, so Settings is the one way left.
                showsOff = true
            } else {
                onFinish(false)
            }
        }
    }
}

enum HomeV2ReminderLayout {
    static let titleWidth: CGFloat = 320
    static let wheelWidth: CGFloat = 300
    static let wheelHeight: CGFloat = 216
    static let footnoteWidth: CGFloat = 190
    static let photoOpacity: Double = 0.8
}

/// Notifications are blocked for the app. Opens the app's own notifications
/// page, and looks again when the person comes back.
struct HomeV2NotificationsOffDrawer: ViewModifier {
    @Binding var isPresented: Bool
    let onAllowed: () -> Void
    var onNotNow: () -> Void = {}
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented) {
                SetupDrawer(
                    title: HomeV2ReminderCopy.offTitle,
                    detail: HomeV2ReminderCopy.offDetail,
                    main: SetupAction(
                        title: HomeV2ReminderCopy.openSettings, identifier: "notifications_off_settings", action: openSettings
                    ),
                    quiet: SetupAction(title: HomeV2OfferCopy.notNow, identifier: "notifications_off_not_now") {
                        isPresented = false
                        onNotNow()
                    }
                )
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, isPresented else { return }
                Task {
                    await NotificationManager.shared.refreshAuthorizationStatus()
                    guard isPresented, NotificationManager.shared.authorizationStatus == .authorized else { return }
                    isPresented = false
                    onAllowed()
                }
            }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }
}

/// The system time wheel, in quarter hours. SwiftUI's own has no step.
struct HomeV2TimeWheel: UIViewRepresentable {
    @Binding var time: Date

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.minuteInterval = 15
        picker.overrideUserInterfaceStyle = .dark
        picker.accessibilityIdentifier = "daily_reminder_time_picker"
        picker.accessibilityLabel = HomeV2ReminderCopy.time
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.time = $time
        if picker.date != time { picker.date = time }
    }

    func makeCoordinator() -> Coordinator { Coordinator(time: $time) }

    final class Coordinator: NSObject {
        var time: Binding<Date>

        init(time: Binding<Date>) { self.time = time }

        @objc func changed(_ picker: UIDatePicker) { time.wrappedValue = picker.date }
    }
}
