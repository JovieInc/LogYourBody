//
// AddPhotoPage.swift
// LogYourBody
//
import SwiftUI

/// One photo on its way to the timeline: ready, saving, or not saved yet.
struct AddPhotoPage: View {
    struct Actions {
        var onClose: () -> Void = {}
        var onDay: (Date) -> Void = { _ in }
        var onPickAnother: () -> Void = {}
        var onSave: () -> Void = {}
    }

    let image: UIImage
    let day: Date
    let status: ProgressPhotoAttachStatus
    var progress: Double = 0
    let actions: Actions
    @State private var picksDay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSaving: Bool { status == .processing || status == .success }
    private var failure: String? {
        if case .failed(let detail) = status { return detail }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: AddPhotoCopy.addPhoto, titleIdentifier: "progress_photo_attach_title") {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: "progress_photo_attach_cancel_button",
                    action: actions.onClose
                )
                .disabled(isSaving)
                .opacity(isSaving ? 0.4 : 1)
            } trailing: {
                EmptyView()
            }
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        photo.frame(height: height(in: geometry.size.height))
                        if let failure {
                            notSaved(failure)
                        } else {
                            dayRow
                        }
                    }
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.top, HomeV2Tokens.Space.row)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            bar
        }
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $picksDay) {
            PhotoDayDrawer(day: day) { picked in
                actions.onDay(picked)
                picksDay = false
            }
        }
    }

    private func height(in available: CGFloat) -> CGFloat {
        min(AddPhotoLayout.photoHeight, max(available - AddPhotoLayout.belowPhoto / 2, HomeV2PhotoLayout.minimumStage))
    }

    private var photo: some View {
        HomeV2Tokens.Colors.composer
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(failure != nil ? AddPhotoLayout.failedPhoto : isSaving ? AddPhotoLayout.savingPhoto : 1)
            }
            .overlay(alignment: .bottom) {
                if isSaving {
                    HomeV2PhotoTrack(fraction: progress)
                        .padding(HomeV2Tokens.Space.compact)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: AddPhotoLayout.photoRadius, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel("Your photo")
            .accessibilityIdentifier("progress_photo_attach_preview")
    }

    private var dayRow: some View {
        Button {
            picksDay = true
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text(AddPhotoCopy.taken)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(AddPhotoCopy.day(day))
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                HomeV2DateTile(date: day, style: Calendar.current.isDateInToday(day) ? .highlighted : .quiet)
                    .accessibilityHidden(true)
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .padding(.top, HomeV2Tokens.Space.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint(AddPhotoCopy.changeDay)
        .accessibilityIdentifier("weekly_photo_date")
    }

    private func notSaved(_ detail: String) -> some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
            Text(AddPhotoCopy.notSaved)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .semibold, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            Text(detail)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progress_photo_attach_status")
    }

    @ViewBuilder private var bar: some View {
        if isSaving {
            HStack {
                Spacer(minLength: 0)
                HomeV2SmallButton(
                    title: AddPhotoCopy.saving, isBusy: true, isEnabled: false,
                    identifier: "progress_photo_attach_submit_button"
                ) {}
            }
            .padding(.horizontal, HomeV2Tokens.MainAction.trailing)
            .padding(.top, HomeV2Tokens.Space.tight)
            .padding(.bottom, CheckInLayout.actionBottom)
        } else {
            SetupActionBar(
                quiet: SetupAction(
                    title: AddPhotoCopy.pickAnother, identifier: "progress_photo_attach_another", action: actions.onPickAnother
                ),
                main: SetupAction(
                    title: failure == nil ? AddPhotoCopy.save : AddPhotoCopy.tryAgain,
                    identifier: "progress_photo_attach_submit_button", action: actions.onSave
                )
            )
        }
    }
}

/// The day a photo was taken, on the same calendar Check-in uses.
private struct PhotoDayDrawer: View {
    let day: Date
    let onPick: (Date) -> Void
    @State private var month: CheckInCalendarMonth
    @State private var height: CGFloat = 400

    init(day: Date, onPick: @escaping (Date) -> Void) {
        self.day = day
        self.onPick = onPick
        _month = State(initialValue: .make(containing: day))
    }

    var body: some View {
        ScrollView {
            CheckInCalendarView(
                month: month, selectedKey: BodyMetricLocalDate.key(for: day), loggedDays: [],
                onShift: shift, onSelect: onPick
            )
            .padding(.top, HomeV2Tokens.Space.inset)
            .padding(.bottom, HomeV2Tokens.Space.tight)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .drawerHitTargets()
        .presentationBackground(HomeV2Tokens.Colors.elevated)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("progress_photo_day_drawer")
    }

    private func shift(_ months: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: months, to: month.start) else { return }
        month = .make(containing: next)
    }
}
