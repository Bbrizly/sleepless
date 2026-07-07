// The popover shown from the menu bar. Lays out, does not compute.

import SwiftUI
import Charts
import AppKit
import SleeplessKit

struct ReportView: View {
    @EnvironmentObject var model: ReportModel

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 12) {
                header
                Divider()
                chart
                Divider()
                verdict
                stateSummary
                Divider()
                footer
            }
            .padding(14)
            .frame(width: 390)

            if model.loading {
                ProgressView()
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .task {
            // Load fresh data whenever the popover opens.
            model.refresh()
        }
    }

    // Battery line plus the window picker and refresh button.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(batteryLine)
                    .font(.system(.body, design: .rounded))
                Spacer()
                Button(action: { model.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }

            Picker("window", selection: $model.window) {
                ForEach(WindowChoice.allCases) { choice in
                    Text(choice.display).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let err = model.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    // "battery 100% -> 62%  drained 38%" from timeline percents.
    private var batteryLine: String {
        guard let tl = model.timeline else { return "battery ?" }
        let start = tl.startPercent.map { "\($0)%" } ?? "?"
        let end = tl.endPercent.map { "\($0)%" } ?? "?"
        if let s = tl.startPercent, let e = tl.endPercent {
            return "battery \(start) -> \(end)  drained \(s - e)%"
        }
        return "battery \(start) -> \(end)"
    }

    // State bands behind the charge curve.
    private var chart: some View {
        Group {
            if model.chargePoints.isEmpty {
                Text("no charge data in this window")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
            } else {
                Chart {
                    ForEach(Array(model.stateBands.enumerated()), id: \.offset) { _, band in
                        RectangleMark(
                            xStart: .value("start", band.start),
                            xEnd: .value("end", band.end)
                        )
                        .foregroundStyle(bandColor(band.state))
                    }
                    ForEach(Array(model.chargePoints.enumerated()), id: \.offset) { _, point in
                        LineMark(
                            x: .value("time", point.date),
                            y: .value("%", point.percent)
                        )
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(.primary)
                    }
                }
                .chartYScale(domain: 0...100)
                .frame(height: 120)
            }
        }
    }

    // Band tint per state.
    private func bandColor(_ state: SleepState) -> Color {
        switch state {
        case .asleep: return .blue.opacity(0.15)
        case .darkWake: return .orange.opacity(0.25)
        case .awake: return .gray.opacity(0.05)
        }
    }

    // Culprit verdict, straight from Report.
    private var verdict: some View {
        Group {
            if let report = model.report() {
                let groups = report.groupedCulprits()
                if let top = groups.first, top.totalOverlap >= Report.culpritThresholdSeconds {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("culprit: \(top.process)")
                            .font(.body).bold()
                        Text(culpritDetail(report: report, top: top))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("all clear. nothing held your Mac awake.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("no verdict yet")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // Secondary line: type, total held time, drain of the longest span.
    private func culpritDetail(report: Report, top: Report.GroupedCulprit) -> String {
        let total = report.duration(top.totalOverlap)
        let type = top.longest.span.type
        let drain = top.longest.drainDuringSpan
        return "\(type)  held \(total)  \(drain)% drained in longest stretch"
    }

    // asleep / awake / dark wake rows with duration and drain.
    private var stateSummary: some View {
        Group {
            if let report = model.report() {
                VStack(alignment: .leading, spacing: 2) {
                    stateRow(report, "asleep", .asleep)
                    stateRow(report, "awake", .awake)
                    stateRow(report, "dark wake", .darkWake)
                }
            }
        }
    }

    private func stateRow(_ report: Report, _ label: String, _ state: SleepState) -> some View {
        let seconds = report.secondsByState[state] ?? 0
        let drain = report.drainByState[state] ?? 0
        return HStack {
            Text(label)
                .frame(width: 80, alignment: .leading)
            Text(report.duration(seconds))
                .frame(width: 90, alignment: .leading)
            Text("drained \(drain)%")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .font(.system(.caption, design: .monospaced))
    }

    // GitHub link and quit.
    private var footer: some View {
        HStack {
            Link("GitHub", destination: URL(string: "https://github.com/Bbrizly/sleepless")!)
                .font(.caption)
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
