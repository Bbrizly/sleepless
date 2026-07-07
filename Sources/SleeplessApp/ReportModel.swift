// Holds the parsed log and the timeline the view draws.

import Foundation
import SleeplessKit

// The window options the user can pick, and how they map to ReportWindow.
enum WindowChoice: String, CaseIterable, Identifiable {
    case lastCharge
    case day
    case week
    case all

    var id: String { rawValue }

    // Short label for the segmented picker.
    var display: String {
        switch self {
        case .lastCharge: return "last charge"
        case .day: return "24h"
        case .week: return "7d"
        case .all: return "all"
        }
    }

    // Label passed to Report for its window text.
    var reportLabel: String {
        switch self {
        case .lastCharge: return "since last unplug"
        case .day: return "last 24h"
        case .week: return "last 7 days"
        case .all: return "whole log"
        }
    }

    var window: ReportWindow {
        switch self {
        case .lastCharge: return .sinceLastUnplug
        case .day: return .hours(24)
        case .week: return .hours(24 * 7)
        case .all: return .all
        }
    }
}

// One charge reading for the chart.
struct ChartPoint {
    let date: Date
    let percent: Int
}

// One state band for the chart background.
struct StateBand {
    let start: Date
    let end: Date
    let state: SleepState
}

@MainActor
final class ReportModel: ObservableObject {
    @Published var timeline: Timeline?
    @Published var window: WindowChoice = .lastCharge {
        didSet {
            // Just rebuild from the log we already have. No new pmset call.
            rebuild()
        }
    }
    @Published var loading = false
    @Published var errorText: String?

    // The last parsed log, kept so window changes do not re-run pmset.
    private var log: ParsedLog?
    private let builder = TimelineBuilder()

    init() {}

    // Run pmset off the main actor, parse, then publish on the main actor.
    func refresh() {
        loading = true
        errorText = nil

        let choice = window
        Task.detached { [builder] in
            do {
                let text = try ReportModel.readPmsetLog()
                let parser = PMSetLogParser()
                let parsed = parser.parse(text)
                let tl = builder.build(from: parsed, window: choice.window)
                await MainActor.run {
                    self.log = parsed
                    self.timeline = tl
                    self.loading = false
                }
            } catch {
                await MainActor.run {
                    self.errorText = "could not read pmset log: \(error.localizedDescription)"
                    self.loading = false
                }
            }
        }
    }

    // Rebuild the timeline from the already-parsed log for the current window.
    private func rebuild() {
        guard let log = log else { return }
        timeline = builder.build(from: log, window: window.window)
    }

    // Charge readings clipped to the current window.
    var chargePoints: [ChartPoint] {
        guard let log = log, let tl = timeline else { return [] }
        let start = tl.windowStart
        let end = tl.windowEnd
        return log.charges
            .filter { $0.time >= start && $0.time <= end }
            .sorted { $0.time < $1.time }
            .map { ChartPoint(date: $0.time, percent: $0.percent) }
    }

    // State spans clipped to the current window.
    var stateBands: [StateBand] {
        guard let tl = timeline else { return [] }
        let start = tl.windowStart
        let end = tl.windowEnd
        var bands: [StateBand] = []
        for span in tl.stateSpans {
            let s = max(span.start, start)
            let e = min(span.end, end)
            if e > s {
                bands.append(StateBand(start: s, end: e, state: span.state))
            }
        }
        return bands
    }

    // Build a Report for the current timeline and window label.
    func report() -> Report? {
        guard let tl = timeline else { return nil }
        return Report(timeline: tl, windowLabel: window.reportLabel)
    }

    // Read the pmset log by running the tool. Same pattern as the CLI:
    // drain the pipe before waiting so a big log cannot deadlock.
    // nonisolated: runs inside the detached task, touches no state.
    nonisolated static func readPmsetLog() throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "log"]

        let pipe = Pipe()
        process.standardOutput = pipe

        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return String(data: data, encoding: .utf8) ?? ""
    }
}
