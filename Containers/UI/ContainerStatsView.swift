import SwiftUI
import Charts

struct ContainerStatsView: View {
    let containerID: String
    @Environment(ContainerStatsStore.self) private var stats

    private var points: [StatsPoint] { stats.points(for: containerID) }
    private var latest: ContainerStatsSample? { stats.samples[containerID] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                chart("CPU", axisLabel: { ($0 / 100).formatted(.percent) }, minimumScale: 5, current: points.last.map { ($0.cpuPercent / 100).formatted(.percent.precision(.fractionLength(1))) }) { $0.cpuPercent }
                chart("Memory", axisLabel: { "\($0.formatted()) MB" }, minimumScale: 50, current: memoryText) { Double($0.memoryBytes) / 1_048_576 }
                if let latest {
                    summary(latest)
                }
            }
            .padding()
        }
    }

    private func chart(_ title: LocalizedStringKey, axisLabel: @escaping (Double) -> String, minimumScale: Double, current: String?, value: @escaping (StatsPoint) -> Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(current ?? "")
                    .font(.title3.monospacedDigit().weight(.medium))
                    .contentTransition(.numericText())
                    .appAnimation(current)
            }
            .accessibilityElement(children: .combine)
            Chart(points) { point in
                AreaMark(x: .value("Time", point.time), y: .value(title, value(point)))
                    .foregroundStyle(.tint.opacity(0.2))
                    .interpolationMethod(.monotone)
                    .accessibilityHidden(true)
                LineMark(x: .value("Time", point.time), y: .value(title, value(point)))
                    .foregroundStyle(.tint)
                    .interpolationMethod(.monotone)
            }
            // Without a floor, the noise of an idle container fills the chart and looks alarming.
            .chartYScale(domain: 0...max(minimumScale, (points.map(value).max() ?? 0) * 1.15))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks { mark in
                    AxisGridLine()
                    AxisValueLabel { if let number = mark.as(Double.self) { Text(verbatim: axisLabel(number)) } }
                }
            }
            .accessibilityLabel(title)
            .frame(height: 140)
            .overlay {
                if points.isEmpty { ProgressView().controlSize(.small) }
            }
        }
    }

    @ViewBuilder
    private func summary(_ sample: ContainerStatsSample) -> some View {
        GroupBox {
            VStack(spacing: 8) {
                tile("Received over the Network", sample.networkRxBytes, style: .file)
                Divider()
                tile("Sent over the Network", sample.networkTxBytes, style: .file)
                Divider()
                tile("Read from Disk", sample.blockReadBytes, style: .file)
                Divider()
                tile("Written to Disk", sample.blockWriteBytes, style: .file)
                Divider()
                fact("Processes", sample.numProcesses?.formatted())
            }
            .padding(6)
        }
    }

    private var memoryText: String? {
        guard let used = points.last?.memoryBytes else { return nil }
        let style = ByteCountFormatStyle(style: .memory)
        guard let limit = latest?.memoryLimitBytes else { return style.format(Int64(used)) }
        return String(localized: "\(style.format(Int64(used))) of \(style.format(Int64(limit)))")
    }

    private func tile(_ title: LocalizedStringKey, _ bytes: Int?, style: ByteCountFormatStyle.Style) -> some View {
        fact(title, bytes.map { ByteCountFormatStyle(style: style, spellsOutZero: false).format(Int64($0)) })
    }

    private func fact(_ title: LocalizedStringKey, _ value: String?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value ?? "—").monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
