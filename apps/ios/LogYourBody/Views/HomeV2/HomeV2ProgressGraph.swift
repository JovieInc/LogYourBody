//
// HomeV2ProgressGraph.swift
// LogYourBody
//
import SwiftUI

struct ProgressGraph: View {
    let period: ProgressPeriod
    @Binding var selection: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    private var plot: ProgressPlot { period.plot }
    private var accent: Color { period.metric.accent }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 24)
                Canvas { context, _ in
                    var round = context // Circles keep their own scale, so a wider phone doesn't stretch them.
                    let stretch: CGFloat = width / 369
                    context.scaleBy(x: stretch, y: 1)
                    context.clip(to: Path(CGRect(x: 0, y: 0, width: 379, height: 206)))
                    context.fill(plot.bars, with: .color(accent.opacity(0.4)))
                    context.fill(plot.lastBar, with: .color(accent))
                    context.stroke(plot.links, with: .color(.gray),
                                   style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.5, 5]))
                    for run in plot.runs {
                        context.drawLayer { layer in
                            layer.fill(run.fill, with: .linearGradient(Gradient(colors: [accent.opacity(0.2), .clear]),
                                                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: 206)))
                            layer.blendMode = .destinationIn
                            let fade = Gradient(colors: [.clear, .white, .white, .white, .clear])
                            layer.fill(run.fill, with: .linearGradient(fade, startPoint: CGPoint(x: run.left, y: 0),
                                                                       endPoint: CGPoint(x: run.right, y: 0)))
                        }
                        context.stroke(run.line, with: .color(accent), lineWidth: 2)
                    }
                    if period.metric != .steps || plot.sparse {
                        round.fill(dots(stretch), with: .color(accent.opacity(plot.sparse ? 1 : 0.42)))
                        if let last = plot.positions.last {
                            marker(last, stretch, in: &round, active: selection == nil)
                        }
                    }
                    if let selection, plot.positions.indices.contains(selection) {
                        marker(plot.positions[selection], stretch, in: &round, active: true)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: drawn || reduceMotion ? proxy.size.width : 0)
                }
                .onAppear {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { drawn = true }
                }
                .overlay {
                    if !plot.sparse && period.metric != .steps {
                        if let low = plot.low {
                            annotation("Low \(period.value(low))", x: plot.lowX, width: width, y: 195)
                        }
                        if let gap = plot.gapLabel {
                            annotation("No readings", x: gap, width: width, y: 174)
                        }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { event in
                    selection = plot.selection(at: event.location.x * 369 / width)
                }.onEnded { _ in selection = nil })
            }
            .frame(height: 206)
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 24)
                ForEach(plot.ticks, id: \.x) { tick in
                    tickLabel(tick, width: width)
                }
            }
            .frame(height: 22)
        }
        .font(.system(size: 12))
        .foregroundStyle(HomeV2Tokens.Colors.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(plot.sparse ? "home_v2_progress_dots" : "home_v2_trend_chart")
        .accessibilityLabel("\(period.metric.title) \(period.summary.range.accessibilityLabel). \(legend)\(plot.gapSpeech)")
        .accessibilityValue(selection.map { describe($0) } ?? "")
        .accessibilityAdjustableAction { direction in
            let index = selection ?? (plot.points.count - 1)
            let next = index + (direction == .increment ? 1 : -1)
            selection = plot.points.indices.contains(next) ? next : nil
        }
    }

    private var legend: String {
        period.metric == .weight && !plot.sparse ? HomeV2TrendPolicy.sevenDayAverageLabel : plot.grouping
    }

    private func describe(_ index: Int) -> String {
        let point = plot.points[index]
        return "\(point.date.formatted()) \(period.value(point)) \(period.unit)"
    }

    /// Typed steps, because release builds time out inferring this as one expression.
    /// The first and last labels sit on the page margins; the others are centered on their dates.
    private func tickLabel(_ tick: ProgressPlot.Tick, width: CGFloat) -> some View {
        let labelWidth: CGFloat = min(64, width / CGFloat(plot.ticks.count))
        let isLast = tick.x >= 369
        let isFirst = tick.x <= 0
        let alignment: Alignment = isLast ? .trailing : isFirst ? .leading : .center
        var center: CGFloat = width * tick.x / 369
        if isLast { center = width + 4 - labelWidth / 2 } else if isFirst { center = 20 + labelWidth / 2 }
        return Text(tick.text)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: labelWidth, alignment: alignment)
            .position(x: center, y: 11)
    }

    private func annotation(_ text: String, x: CGFloat, width: CGFloat, y: CGFloat) -> some View {
        Text(text).lineLimit(1).minimumScaleFactor(0.6).frame(width: 104)
            .position(x: min(width - 32, max(54, width * x / 369)), y: y)
    }

    private func dots(_ stretch: CGFloat) -> Path {
        let radius: CGFloat = plot.sparse ? 4 : 1.6
        var path = Path()
        for point in plot.positions {
            path.addEllipse(in: CGRect(x: point.x * stretch - radius, y: point.y - radius,
                                       width: radius * 2, height: radius * 2))
        }
        return path
    }

    private func marker(_ point: CGPoint, _ stretch: CGFloat, in context: inout GraphicsContext, active: Bool) {
        let circle = Path(ellipseIn: CGRect(x: max(0, point.x * stretch - 5), y: point.y - 5, width: 10, height: 10))
        context.stroke(circle, with: .color(HomeV2Tokens.Colors.canvas), lineWidth: 4)
        context.fill(circle, with: .color(active ? .white : .gray))
    }
}
