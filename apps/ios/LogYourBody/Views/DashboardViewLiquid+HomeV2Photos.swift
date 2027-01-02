//
// DashboardViewLiquid+HomeV2Photos.swift
// LogYourBody
//
import SwiftUI

/// Where a photo tool goes. Presented from the grid or from one photo; the
/// item changes in place when one tool leads to another.
enum HomeV2PhotoRoute: Identifiable, Equatable {
    case compare(HomeV2PhotoPair)
    case pick(HomeV2PhotoPair, HomeV2PhotoSide, then: HomeV2PhotoTool)
    case allPhotos
    case share(HomeV2PhotoPair)
    case timelapse
    case insufficientPhotos(HomeV2PhotoTool)

    var id: String {
        switch self {
        case .compare(let pair): return "compare-\(pair.id)"
        case .pick(let pair, let side, let tool): return "pick-\(pair.id)-\(side.rawValue)-\(tool.id)"
        case .allPhotos: return "all"
        case .share(let pair): return "share-\(pair.id)"
        case .timelapse: return "timelapse"
        case .insufficientPhotos(let tool): return "insufficient-\(tool.id)"
        }
    }

    static func destination(for tool: HomeV2PhotoTool, pair: HomeV2PhotoPair?) -> Self? {
        switch tool {
        case .compare: return pair.map(Self.compare) ?? .insufficientPhotos(tool)
        case .share: return pair.map(Self.share) ?? .insufficientPhotos(tool)
        case .allPhotos: return .allPhotos
        case .timelapse: return .timelapse
        case .timeline: return nil
        }
    }

    /// The pair with one side swapped, older photo first.
    static func swapping(
        _ side: HomeV2PhotoSide, of pair: HomeV2PhotoPair, to index: Int, days: [Date]
    ) -> HomeV2PhotoPair {
        let kept = side == .first ? pair.after : pair.before
        guard days.indices.contains(index), days.indices.contains(kept), index != kept else { return pair }
        return days[index] <= days[kept]
            ? HomeV2PhotoPair(before: index, after: kept)
            : HomeV2PhotoPair(before: kept, after: index)
    }
}

extension DashboardViewLiquid {
    var homeV2Formatters: HomeV2Formatters {
        let system = currentMeasurementSystem
        return HomeV2Formatters(
            dateText: { formatHUDDate($0.date) },
            weightText: { formatTrendWeightHeadline($0, usesTrend: weightUsesTrend) },
            weightValue: { metric in
                guard let weight = metric.weight else { return nil }
                return convertWeight(weight, to: system) ?? weight
            },
            bodyFatText: { metric in
                let base = formatBodyFatValue(metric.bodyFatPercentage)
                return base == "–" ? base : "\(base)%"
            },
            ffmiValue: { homeV2FFMIValue($0) },
            weightUnit: homeV2DisplayUnit
        )
    }

    /// FFMI for one day from that day's own numbers, so compare reads "Derived".
    func homeV2FFMIValue(_ metric: BodyMetrics) -> Double? {
        HomeV2EditorialPolicy.ffmi(
            in: metric, owner: authManager.currentUser?.id,
            heightCm: authManager.currentUser?.profile?.height
        )
    }

    /// The pair a tool starts from: the first photo against the selected one.
    var homeV2DefaultPair: HomeV2PhotoPair? {
        let chronological = HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics)
        guard let first = chronological.first, let last = chronological.last, first != last else { return nil }
        let after = chronological.contains(selectedIndex) && selectedIndex != first ? selectedIndex : last
        return HomeV2PhotoPair(before: first, after: after)
    }

    func openHomeV2PhotoTool(_ tool: HomeV2PhotoTool) {
        HapticManager.shared.selection()
        homeV2PhotoRoute = HomeV2PhotoRoute.destination(for: tool, pair: homeV2DefaultPair)
    }

    /// Presented from `photoTimelineRoot`, the same level as the menu cover, so
    /// the presentation context is the HUD's own. Tools present from here.
    var homeV2PhotoViewer: some View {
        HomeV2PhotoViewer(
            bodyMetrics: bodyMetrics,
            selectedIndex: $selectedIndex,
            formatters: homeV2Formatters,
            outline: $pendingOutline,
            onClose: { isHomeV2ViewerPresented = false },
            onTool: { openHomeV2PhotoTool($0) }
        )
        .fullScreenCover(item: $homeV2PhotoRoute) { route in
            homeV2PhotoRouteView(route)
        }
    }

    @ViewBuilder
    func homeV2PhotoRouteView(_ route: HomeV2PhotoRoute) -> some View {
        let close = { homeV2PhotoRoute = nil }
        switch route {
        case .compare(let pair):
            HomeV2CompareView(
                bodyMetrics: bodyMetrics, pair: pair, formatters: homeV2Formatters,
                onClose: close,
                onShare: { homeV2PhotoRoute = .share(pair) },
                onPick: { homeV2PhotoRoute = .pick(pair, $0, then: .compare) }
            )
        case .pick(let pair, let side, let tool):
            HomeV2AllPhotosView(
                bodyMetrics: bodyMetrics, formatters: homeV2Formatters,
                mode: .pick(side, other: side == .first ? pair.after : pair.before),
                onSelect: { index in
                    let chosen = HomeV2PhotoRoute.swapping(side, of: pair, to: index, days: bodyMetrics.map(\.date))
                    homeV2PhotoRoute = HomeV2PhotoRoute.destination(for: tool, pair: chosen)
                },
                onClose: { homeV2PhotoRoute = HomeV2PhotoRoute.destination(for: tool, pair: pair) }
            )
        case .allPhotos:
            HomeV2AllPhotosView(
                bodyMetrics: bodyMetrics, formatters: homeV2Formatters, mode: .browse,
                onSelect: { index in
                    selectedIndex = index
                    close()
                },
                onClose: close,
                onTool: { tool in
                    // One photo is right behind this page, and its strip is the timeline.
                    if tool == .timeline { close() } else { openHomeV2PhotoTool(tool) }
                },
                onAddPhoto: { presentHomePhotoAdd() }
            )
        case .share(let pair):
            HomeV2ShareView(
                bodyMetrics: bodyMetrics, pair: pair, formatters: homeV2Formatters,
                onCancel: close,
                onPick: { homeV2PhotoRoute = .pick(pair, $0, then: .share) }
            )
        case .insufficientPhotos(let tool):
            HomeV2OnePhotoPage(
                tool: tool,
                photoURL: HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics).last.flatMap { bodyMetrics[$0].photoUrl },
                onClose: close, onAddPhoto: { presentHomePhotoAdd() }
            )
        case .timelapse:
            HomeV2TimelapseView(
                bodyMetrics: bodyMetrics, onClose: close,
                onShare: { openHomeV2PhotoTool(.share) }
            )
        }
    }

    /// All photos from Today. A photo opens on its own page.
    var homeV2AllPhotosFromHome: some View {
        HomeV2AllPhotosView(
            bodyMetrics: bodyMetrics,
            formatters: homeV2Formatters,
            mode: .browse,
            onSelect: { openHomeV2Photo($0) },
            onClose: { isHomeV2AllPhotosPresented = false },
            onTool: { tool in
                if tool == .timeline, let newest = HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics).last {
                    openHomeV2Photo(newest)
                } else {
                    openHomeV2PhotoTool(tool)
                }
            },
            onAddPhoto: { presentHomePhotoAdd() }
        )
        .fullScreenCover(item: $homeV2PhotoRoute) { route in
            homeV2PhotoRouteView(route)
        }
    }

    private func openHomeV2Photo(_ index: Int) {
        selectedIndex = index
        homeV2AfterPhotos = .viewer
        isHomeV2AllPhotosPresented = false
    }

    /// Adding a photo opens its own page, so the photos close first.
    func presentHomePhotoAdd() {
        homeV2AfterPhotos = .add
        homeV2PhotoRoute = nil
        isHomeV2ViewerPresented = false
        isHomeV2AllPhotosPresented = false
    }

    /// Runs once the photos are fully gone. iPhone drops a page that opens
    /// while another is still closing, and two stacked pages take longer to close.
    func openAfterPhotos() {
        guard let next = homeV2AfterPhotos else { return }
        homeV2AfterPhotos = nil
        switch next {
        case .viewer: isHomeV2ViewerPresented = true
        case .add: presentProgressPhotoAttach(for: homeV2DisplayedTodayMetric())
        case .addTo(let metric): presentProgressPhotoAttach(for: metric)
        case .allPhotos: isHomeV2AllPhotosPresented = true
        }
    }

    /// Old photos just came in from Your page, and the person wants to see them.
    func showAllPhotosAfterYourPage() {
        guard isHomeV2SettingsPresented else { return }
        homeV2AfterPhotos = .allPhotos
        Task {
            await viewModel.refreshData(authManager: authManager, realtimeSyncManager: realtimeSyncManager)
            refreshGlobalTimelineStore()
            isHomeV2SettingsPresented = false
        }
    }
}

/// What opens once the page on top has closed.
enum HomeV2AfterPhotos {
    case allPhotos
    case viewer
    case add
    case addTo(BodyMetrics)
}
