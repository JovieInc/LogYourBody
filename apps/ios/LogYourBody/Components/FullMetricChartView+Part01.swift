import SwiftUI
import Charts

extension FullMetricChartView {
var body: some View {
        ZStack(alignment: .top) {
            Color.metricCanvas.ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        headlineBlock
                        chartCard
                        relatedMetricsRow
                        historyBlock
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .padding(.top, 8)
                }
                .overlay(alignment: .trailing) {
                    historyScrubber(proxy: proxy)
                }
            }
        }
        .accessibilityIdentifier("metric_detail_screen")
        .worldClassScreen(.metricDetail)
        .modifier(ContextualMetricShareModifier(
            payload: contextualSharePayload,
            isVisible: isShareContextVisible && !showingHistoryDeleteConfirmation,
            directRequest: $showsMetricShare
        ))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(false)
        .toolbar {
            if contextualSharePayload != nil {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showsMetricShare = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share \(title)")
                        .accessibilityIdentifier("metric_detail_share_button")
                }
            }
            if let onAdd {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        HapticManager.shared.selection()
                        onAdd()
                    } label: {
                        Image(systemName: "plus")
                            .scaledSystemFont(size: 16, weight: .semibold, relativeTo: .callout)
                            .foregroundColor(Color.metricAccent)
                    }
                    .accessibilityLabel("Add Entry")
                }
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .task(id: chartDataFingerprint) {
            await preprocessChartDataIfNeeded()
        }
        .task(id: metricEntries?.entries.count ?? 0) {
            await preprocessHistorySectionsIfNeeded()
        }
        .onChange(of: selectedTimeRange) { _, _ in
            if !usesStatsTruth { activePoint = nil }
            HapticManager.shared.selection()
        }
        .onChange(of: chartMode) { _, _ in
            activePoint = nil
            HapticManager.shared.selection()
        }
        .alert(
            MetricHistoryDeletion.supportsBodyMetricDeletion(historyEntryPendingDeletion?.metricType)
                ? "Delete Entry?" : "Deletion unavailable",
            isPresented: $showingHistoryDeleteConfirmation,
            presenting: historyEntryPendingDeletion
        ) { request in
            if MetricHistoryDeletion.supportsBodyMetricDeletion(request.metricType) {
                Button("Delete", role: .destructive) {
                    Task {
                        await deleteHistoryEntry(request.entry, metricType: request.metricType)
                    }
                }
                Button("Cancel", role: .cancel) {
                    historyEntryPendingDeletion = nil
                }
            } else {
                Button("OK", role: .cancel) {
                    historyEntryPendingDeletion = nil
                }
            }
        } message: { request in
            if MetricHistoryDeletion.supportsBodyMetricDeletion(request.metricType) {
                Text("This will remove the entry and update your history.")
            } else {
                Text("This entry can’t be deleted from this history yet. Nothing will be removed.")
            }
        }
    }

var contextualSharePayload: BodyScoreSharePayload? {
        if usesStatsTruth, let snapshot = observationSnapshot {
            return .contextual([snapshot], selected: snapshot.kind)
        }
        guard let kind = ContextualMetricKind.from(title: title) else { return nil }
        let point = validatedActivePoint
        let isSmoothed = point != nil && chartMode == .trend
        let selected = ContextualMetricSnapshot(
            kind: kind, value: headlineValueText, unit: unit,
            observation: headlineDateText, range: selectedTimeRange.accessibilityLabel,
            trend: isSmoothed ? "Smoothed" : nil,
            provenance: ContextualMetricDetailPolicy.source(
                point: point, entries: metricEntries?.entries ?? [],
                fallback: shareSnapshots.first { $0.kind == kind }?.provenance,
                isSmoothed: isSmoothed
            ),
            evidence: point.map {
                ContextualMetricEvidencePolicy.label(
                    for: kind, isEstimated: $0.isEstimated,
                    isSmoothed: isSmoothed && kind == .weight)
            } ?? shareSnapshots.first { $0.kind == kind }?.evidence
        )
        return .contextual(shareSnapshots.filter { $0.kind != kind } + [selected], selected: kind)
    }

var headlineBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .scaledSystemFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .foregroundColor(iconColor)
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(iconColor.opacity(0.16))
                    )

                Text(usesStatsTruth ? "Observation" : "Latest")
                    .scaledSystemFont(size: 14, weight: .semibold, relativeTo: .footnote)
                    .foregroundColor(Color.metricTextSecondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(headlineValueText)
                        .font(.system(size: headlineValueFontSize, weight: .semibold, design: .default))
                        .foregroundColor(.white)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.58)
                        .layoutPriority(2)
                        .accessibilityIdentifier("metric_detail_headline")

                    if !unit.isEmpty {
                        Text(unit)
                            .scaledSystemFont(size: 16, weight: .medium, relativeTo: .callout)
                            .foregroundColor(Color.metricTextSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }

                Text(usesStatsTruth ? headlineDateText : (activePoint == nil ? "Updated \(headlineDateText)" : headlineDateText))
                    .scaledSystemFont(size: 15, weight: .medium, relativeTo: .subheadline)
                    .foregroundColor(Color.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if usesStatsTruth, let snapshot = observationSnapshot {
                Text([snapshot.evidence, snapshot.provenanceLabel, snapshot.range, snapshot.trend, synchronizationText]
                    .compactMap { $0 }.joined(separator: "\n"))
                    .font(.footnote)
                    .foregroundStyle(Color.metricTextSecondary)
                    .accessibilityIdentifier("metric_detail_observation_context")
            } else if let stats = computeSeriesStats(for: displayedSeries) {
                HStack(spacing: 12) {
                    statsCell(
                        title: "Average",
                        value: formatStatValue(stats.average),
                        caption: selectedTimeRange.rawValue
                    )

                    statsCell(
                        title: "Change",
                        value: formatDeltaValueCompact(stats.delta),
                        caption: selectedTimeRange.rawValue,
                        valueColor: deltaColor(for: stats.delta),
                        alignRight: true
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metric_detail_headline_block")
    }

@ViewBuilder
    func statsCell(
        title: String,
        value: String,
        caption: String,
        valueColor: Color = .white,
        alignRight: Bool = false
    ) -> some View {
        VStack(
            alignment: alignRight ? .trailing : .leading,
            spacing: 2
        ) {
            Text(title)
                .scaledSystemFont(size: 11, weight: .medium, relativeTo: .caption2)
                .foregroundColor(Color.metricTextSecondary)

            Text(value)
                .scaledSystemFont(size: 15, weight: .semibold, relativeTo: .subheadline)
                .foregroundColor(valueColor)
                .multilineTextAlignment(alignRight ? .trailing : .leading)

            Text(caption)
                .scaledSystemFont(size: 11, weight: .medium, relativeTo: .caption2)
                .foregroundColor(Color.metricTextTertiary)
        }
        .frame(maxWidth: .infinity, alignment: alignRight ? .trailing : .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

func formatDeltaValueCompact(_ delta: Double) -> String {
        let formatter: NumberFormatter

        if unit == "%" {
            formatter = MetricFormatterCache.formatter(minFractionDigits: 0, maxFractionDigits: 1)
        } else if isStepsMetric {
            formatter = MetricFormatterCache.formatter(minFractionDigits: 0, maxFractionDigits: 0)
        } else {
            formatter = MetricFormatterCache.formatter(minFractionDigits: 0, maxFractionDigits: 1)
        }

        let absoluteValue = abs(delta)
        let formatted = formatter.string(from: NSNumber(value: absoluteValue))
            ?? String(format: unit == "%" ? "%.1f" : "%.1f", absoluteValue)

        let prefix = delta > 0 ? "+" : "–"
        return "\(prefix)\(formatted)"
    }

var historySections: [HistorySection] {
        guard let payload = metricEntries, !payload.entries.isEmpty else { return [] }
        return makeHistorySections(from: payload.entries)
    }

var displayedHistorySections: [HistorySection] {
        if let cached = localHistorySections {
            return cached
        }
        return historySections
    }

var timeRangeSelector: some View {
        JovieSegmentedControl(
            selection: $selectedTimeRange,
            items: Array(TimeRange.allCases),
            title: { $0.rawValue },
            accessibilityLabel: { $0.accessibilityLabel },
            accessibilityHint: { "Shows \($0.accessibilityLabel.lowercased()) of data" },
            accessibilityIdentifier: { "metric_detail_range_\($0.rawValue)" },
            selectedTint: .white,
            selectedForeground: .black,
            unselectedForeground: .metricTextPrimary
        )
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("metric_detail_range_selector")
    }

var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            chartHeader
            if isLoadingData {
                chartSkeleton
            } else if activeSeries.isEmpty {
                Text("No data available for this range.")
                    .scaledSystemFont(size: 15, weight: .medium, relativeTo: .subheadline)
                    .foregroundColor(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity, minHeight: chartHeight, alignment: .center)
            } else {
                chartView
                    .frame(height: chartHeight)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metric_detail_chart")
    }

@ViewBuilder
    var relatedMetricsRow: some View {
        if !relatedMetrics.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Related")
                    .scaledSystemFont(size: 17, weight: .semibold, relativeTo: .headline)
                    .foregroundColor(.white)

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 12) {
                        ForEach(relatedMetrics) { metric in
                            relatedMetricTile(metric)
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        ForEach(relatedMetricRows.indices, id: \.self) { index in
                            let row = relatedMetricRows[index]

                            HStack(spacing: 12) {
                                ForEach(row) { metric in
                                    relatedMetricTile(metric)
                                }

                                if row.count == 1 {
                                    Color.clear
                                        .frame(maxWidth: .infinity)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("metric_detail_related_metrics")
        }
    }

    private var relatedMetricRows: [[MetricDetailRelatedMetric]] {
        stride(from: 0, to: relatedMetrics.count, by: 2).map { start in
            let end = min(start + 2, relatedMetrics.count)
            return Array(relatedMetrics[start..<end])
        }
    }

func relatedMetricTile(_ metric: MetricDetailRelatedMetric) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: metric.systemImageName)
                    .scaledSystemFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundColor(relatedMetricAccent(for: metric.id))

                Text(metric.title)
                    .scaledSystemFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundColor(Color.metricTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Text(metric.value)
                .monospacedDigit()
                .scaledSystemFont(size: 18, weight: .semibold, relativeTo: .headline)
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(metric.caption)
                .scaledSystemFont(size: 11, weight: .medium, relativeTo: .caption2)
                .foregroundColor(Color.metricTextTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.065))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title), \(metric.value), \(metric.caption)")
        .accessibilityIdentifier("metric_detail_related_metric_\(metric.id)")
    }

func relatedMetricAccent(for id: String) -> Color {
        switch id {
        case "steps":
            return Color.metricAccentSteps
        case "weight":
            return Color.metricAccentWeight
        case "body_fat":
            return Color.metricAccentBodyFat
        case "ffmi":
            return Color.metricAccentFFMI
        case "body_score":
            return Color.metricAccent
        default:
            return Color.metricAccent
        }
    }

var chartSkeleton: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Subtitle placeholder
            SkeletonView(width: 140, height: 14, cornerRadius: 8)

            // Chart area placeholder
            SkeletonView(height: chartHeight - 40, cornerRadius: 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: chartHeight, alignment: .topLeading)
    }

var chartHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            timeRangeSelector
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .center, spacing: 12) {
                if usesStatsTruth {
                    Text("\(observationSummary.periodLabel) · Observations; gaps unfilled")
                        .font(.footnote)
                        .foregroundStyle(Color.metricTextSecondary)
                } else {
                    chartModeToggle
                }

                Spacer()
            }

            if let goalValue = plottedGoalValue {
                goalLegend(goalValue)
            }

            if shouldShowPresenceLegend {
                chartPresenceLegend
            }
        }
    }

var chartPresenceLegend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visiblePresenceLegendItems) { item in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(chartPointColor(for: item.presence))
                            .frame(width: 7, height: 7)

                        Text(item.label)
                            .scaledSystemFont(size: 11, weight: .semibold, relativeTo: .caption2)
                            .foregroundColor(Color.metricTextSecondary)

                        if item.total > 0 {
                            Text("\(item.total)")
                                .scaledSystemFont(size: 11, weight: .semibold, relativeTo: .caption2)
                                .foregroundColor(Color.metricTextTertiary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                    )
                    .accessibilityLabel("\(item.label), \(item.total) \(pointCountLabel(for: item.total))")
                }
            }
        }
    }

    var chartModeToggle: some View {
        HStack(spacing: 8) {
            ForEach(ChartMode.allCases, id: \.self) { mode in
                let isSelected = chartMode == mode

                Button {
                    chartMode = mode
                } label: {
                    Text(mode.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(
                            isSelected ? Color.metricAccent : Color.metricTextSecondary
                        )
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(isSelected ? Color.metricAccent.opacity(0.18) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(mode.label)
                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                .accessibilityHint("Changes the chart to \(mode.label.lowercased()) values")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityIdentifier("metric_detail_mode_\(mode.label.lowercased())")
            }
        }
    }

    func goalLegend(_ goalValue: Double) -> some View {
        let value = formatHeadlineValue(goalValue)
        let displayValue = unit.isEmpty ? value : "\(value) \(unit)"

        return HStack(spacing: 8) {
            Circle()
                .fill(Color.metricAccent.opacity(0.8))
                .frame(width: 7, height: 7)

            Text("Goal \(displayValue)")
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color.metricTextSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.06))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal \(displayValue)")
        .accessibilityIdentifier("metric_detail_goal_legend")
    }

var chartView: some View {
        Chart {
            let series = activeSeries

            if isStepsMetric {
                ForEach(series) { point in
                    let isToday = Calendar.current.isDateInToday(point.date)
                    BarMark(
                        x: .value("Date", point.date),
                        y: .value("Value", point.value),
                        width: selectedTimeRange == .week1 ? .fixed(18) : .automatic
                    )
                    .foregroundStyle(
                        isToday
                            ? chartPointColor(for: point.presence)
                            : chartPointColor(for: point.presence).opacity(0.62)
                    )
                }
            } else if usesStatsTruth {
                ForEach(series) { point in
                    PointMark(x: .value("Observation date", point.date), y: .value("Value", point.value))
                        .symbolSize(chartPointSymbolSize(for: point.presence))
                        .foregroundStyle(chartPointColor(for: point.presence))
                }
            } else {
                ForEach(series) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Value", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: chartMode == .trend ? 3 : 2, lineCap: .round))
                    .foregroundStyle(Color.metricChartLine)

                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Value", point.value)
                    )
                    .symbolSize(chartPointSymbolSize(for: point.presence))
                    .foregroundStyle(chartPointColor(for: point.presence))
                    .opacity(chartPointOpacity(for: point.presence))
                    .accessibilityLabel(chartPointAccessibilityLabel(for: point))

                    if chartMode == .trend {
                        AreaMark(
                            x: .value("Date", point.date),
                            yStart: .value("Baseline", minSeriesValue ?? point.value),
                            yEnd: .value("Value", point.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                gradient: Gradient(colors: [Color.metricChartFillTop, Color.metricChartFillBottom]),
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
            }

            if let goalValue = plottedGoalValue {
                RuleMark(y: .value("Goal", goalValue))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.metricAccent.opacity(0.45))
            }

            if let stats = usesStatsTruth ? observationSummary.stats : computeSeriesStats(for: activeSeries) {
                RuleMark(y: .value("Average", stats.average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .foregroundStyle(Color.metricGridMajor.opacity(0.6))
            }

            if let focus = selectedFocusPoint {
                RuleMark(x: .value("Selected", focus.date))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.white.opacity(0.4))

                PointMark(
                    x: .value("Selected", focus.date),
                    y: .value("Selected Value", focus.value)
                )
                .symbolSize(120)
                .foregroundStyle(Color.clear)
                .annotation(position: .top) {
                    selectedPointCallout(for: focus)
                }
                .symbol(CircleSymbol())
                .foregroundStyle(Color.metricChartLine)
                .accessibilityLabel("Selected \(chartPointAccessibilityLabel(for: focus))")
            }
        }
        .chartXAxis {
            if selectedTimeRange == .week1 || selectedTimeRange == .month1 {
                AxisMarks(values: .automatic(desiredCount: xAxisTickCount)) { _ in
                    AxisGridLine(centered: true, stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.metricGridMajor.opacity(0.25))
                    AxisTick()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .foregroundStyle(Color.metricTextSecondary)
                        .font(.caption2.weight(.medium))
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: xAxisTickCount)) { _ in
                    AxisGridLine(centered: true, stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.metricGridMajor.opacity(0.25))
                    AxisTick()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                        .foregroundStyle(Color.metricTextSecondary)
                        .font(.caption2.weight(.medium))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(centered: true, stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.metricGridMajor.opacity(0.4))
                AxisValueLabel()
                    .foregroundStyle(Color.metricTextSecondary)
                    .font(.caption2.weight(.medium))
            }
        }
        .chartXScale(domain: chartDisplayInterval)
        .chartYScale(domain: .automatic(includesZero: isStepsMetric && usesStatsTruth))
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard let plotFrame = proxy.plotFrame else {
                                    return
                                }

                                let frame = geo[plotFrame]
                                let locationX = value.location.x - frame.origin.x
                                guard locationX >= 0, locationX <= frame.size.width else { return }
                                if let date: Date = proxy.value(atX: locationX) {
                                    if !isScrubbing {
                                        isScrubbing = true
                                        HapticManager.shared.selection()
                                    }
                                    if let focus = nearestPoint(to: date) {
                                        activePoint = focus
                                        selectedTimelineDate = focus.date
                                    }
                                }
                            }
                            .onEnded { _ in
                                isScrubbing = false
                                if !usesStatsTruth { activePoint = nil }
                            }
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) chart")
        .accessibilityValue(chartAccessibilityValue)
        .accessibilityHint(chartAccessibilityHint)
        .accessibilityAdjustableAction { direction in
            adjustChartFocus(for: direction)
        }
        .accessibilityIdentifier("metric_detail_chart_plot")
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: activeSeries.count)
    }

func selectedPointCallout(for point: MetricChartDataPoint) -> some View {
        VStack(spacing: 4) {
            Text(formatHeadlineValue(point.value))
                .scaledSystemFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundColor(.black)
            Text(point.date.formatted(.dateTime.month().day()))
                .scaledSystemFont(size: 11, weight: .medium, relativeTo: .caption2)
                .foregroundColor(.black.opacity(0.7))
            Text(presenceLabel(for: point.presence))
                .scaledSystemFont(size: 10, weight: .semibold, relativeTo: .caption2)
                .foregroundColor(.black.opacity(0.62))
        }
        .padding(.horizontal, 12).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color.white)
        )
        .overlay(
            Capsule()
                .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
        )
    }
}
