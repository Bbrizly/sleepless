// Builds a timeline of sleep state, drain, and culprit assertions.

import Foundation

// High level power state at a moment.
public enum SleepState {
    case awake
    case asleep
    case darkWake
}

// A stretch of time in one state.
public struct StateSpan {
    public let start: Date
    public let end: Date
    public let state: SleepState

    public init(start: Date, end: Date, state: SleepState) {
        self.start = start
        self.end = end
        self.state = state
    }
}

// Which slice of the log to report on.
public enum ReportWindow {
    case sinceLastUnplug
    case hours(Int)
    case all
}

// A paired display-off stretch.
public struct DisplayOffSpan {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

// A paired assertion stretch from Created to Released or TimedOut.
public struct AssertionSpan {
    public let start: Date
    public let end: Date
    public let process: String
    public let type: String
    public let name: String

    public init(start: Date, end: Date, process: String, type: String, name: String) {
        self.start = start
        self.end = end
        self.process = process
        self.type = type
        self.name = name
    }
}

// A scored assertion span, ranked as a possible culprit.
public struct CulpritCandidate {
    public let span: AssertionSpan
    public let overlapSeconds: TimeInterval
    public let drainDuringSpan: Int

    public init(span: AssertionSpan, overlapSeconds: TimeInterval, drainDuringSpan: Int) {
        self.span = span
        self.overlapSeconds = overlapSeconds
        self.drainDuringSpan = drainDuringSpan
    }
}

// A wake stretch: from a wake or dark wake event until the next sleep.
public struct WakeStretch {
    public let time: Date
    public let isDarkWake: Bool
    public let reason: String
    public let awakeSeconds: TimeInterval
    public let drain: Int

    public init(time: Date, isDarkWake: Bool, reason: String, awakeSeconds: TimeInterval, drain: Int) {
        self.time = time
        self.isDarkWake = isDarkWake
        self.reason = reason
        self.awakeSeconds = awakeSeconds
        self.drain = drain
    }
}

// The full computed timeline for a chosen window.
public struct Timeline {
    public let windowStart: Date
    public let windowEnd: Date
    public let stateSpans: [StateSpan]
    public let secondsByState: [SleepState: TimeInterval]
    public let drainByState: [SleepState: Int]
    public let culprit: CulpritCandidate?
    public let runnerUps: [CulpritCandidate]
    public let wakes: [WakeStretch]
    public let startPercent: Int?
    public let endPercent: Int?
    public let ignoredLineCount: Int
}

public struct TimelineBuilder {

    // Types that block real system sleep. Presence of these is what we hunt.
    public static let systemSleepPreventingTypes: Set<String> = [
        "PreventSystemSleep",
        "InternalPreventSleep",
        "PreventUserIdleSystemSleep",
        "BackgroundTask",
        "NetworkClientActive",
        "ApplePushServiceTask",
        "InteractivePushServiceTask"
    ]

    public init() {}

    public func build(from log: ParsedLog, window: ReportWindow) -> Timeline {
        // With nothing captured there is no window to build.
        guard let logStart = log.logStart, let logEnd = log.logEnd else {
            let empty = Timeline(windowStart: Date.distantPast,
                                 windowEnd: Date.distantPast,
                                 stateSpans: [],
                                 secondsByState: [:],
                                 drainByState: [:],
                                 culprit: nil,
                                 runnerUps: [],
                                 wakes: [],
                                 startPercent: nil,
                                 endPercent: nil,
                                 ignoredLineCount: log.ignoredLineCount)
            return empty
        }

        let sortedCharges = log.charges.sorted { $0.time < $1.time }
        let stateSpans = buildStateSpans(log: log, logStart: logStart, logEnd: logEnd)
        let displayOff = buildDisplayOffSpans(log: log, logStart: logStart, logEnd: logEnd)
        let assertionSpans = buildAssertionSpans(log: log, logEnd: logEnd)

        // Resolve the window bounds.
        let windowStart = resolveWindowStart(window: window,
                                              logStart: logStart,
                                              logEnd: logEnd,
                                              charges: sortedCharges)
        let windowEnd = logEnd

        // Percent at each end of the window.
        let startPercent = chargeAt(windowStart, charges: sortedCharges)
        let endPercent = chargeAt(windowEnd, charges: sortedCharges)

        // Per-state seconds and drain, clipped to the window.
        var secondsByState: [SleepState: TimeInterval] = [:]
        var drainByState: [SleepState: Int] = [:]
        for span in stateSpans {
            guard let (cs, ce) = clip(span.start, span.end, toStart: windowStart, toEnd: windowEnd) else {
                continue
            }
            secondsByState[span.state, default: 0] += ce.timeIntervalSince(cs)
            let startPct = chargeAt(cs, charges: sortedCharges)
            let endPct = chargeAt(ce, charges: sortedCharges)
            if let s = startPct, let e = endPct {
                drainByState[span.state, default: 0] += (s - e)
            }
        }

        // Score every candidate culprit.
        let candidates = scoreCandidates(assertionSpans: assertionSpans,
                                         stateSpans: stateSpans,
                                         displayOff: displayOff,
                                         windowStart: windowStart,
                                         windowEnd: windowEnd,
                                         charges: sortedCharges)
        let ranked = candidates.sorted { $0.overlapSeconds > $1.overlapSeconds }
        let culprit = ranked.first
        let runnerUps = ranked.count > 1 ? Array(ranked.dropFirst()) : []

        // Wake list within the window.
        let wakes = buildWakes(log: log,
                               windowStart: windowStart,
                               windowEnd: windowEnd,
                               logEnd: logEnd,
                               charges: sortedCharges)

        return Timeline(windowStart: windowStart,
                        windowEnd: windowEnd,
                        stateSpans: stateSpans,
                        secondsByState: secondsByState,
                        drainByState: drainByState,
                        culprit: culprit,
                        runnerUps: runnerUps,
                        wakes: wakes,
                        startPercent: startPercent,
                        endPercent: endPercent,
                        ignoredLineCount: log.ignoredLineCount)
    }

    // Build state spans across the whole log from power events.
    private func buildStateSpans(log: ParsedLog, logStart: Date, logEnd: Date) -> [StateSpan] {
        let events = log.powerEvents.sorted { $0.time < $1.time }

        // Decide the state the log opens in.
        var current: SleepState
        if let first = events.first {
            switch first {
            case .sleep: current = .awake
            case .wake: current = .asleep
            case .darkWake: current = .asleep
            }
        } else {
            current = .awake
        }

        var spans: [StateSpan] = []
        var spanStart = logStart

        for event in events {
            let newState: SleepState
            switch event {
            case .sleep: newState = .asleep
            case .wake: newState = .awake
            case .darkWake: newState = .darkWake
            }
            // Emit a span only on a real state change.
            if newState != current {
                if event.time > spanStart {
                    spans.append(StateSpan(start: spanStart, end: event.time, state: current))
                }
                spanStart = event.time
                current = newState
            }
        }

        // Close the final span at the end of the log.
        if logEnd > spanStart {
            spans.append(StateSpan(start: spanStart, end: logEnd, state: current))
        }
        return spans
    }

    // Pair each display-off with the next display-on.
    private func buildDisplayOffSpans(log: ParsedLog, logStart: Date, logEnd: Date) -> [DisplayOffSpan] {
        // No display events at all: treat the whole log as display-off.
        if log.displayEvents.isEmpty {
            return [DisplayOffSpan(start: logStart, end: logEnd)]
        }

        let events = log.displayEvents.sorted { $0.time < $1.time }
        var spans: [DisplayOffSpan] = []
        var openOff: Date? = nil

        for event in events {
            switch event {
            case .off(let t):
                // Keep the earliest open off if several stack up.
                if openOff == nil {
                    openOff = t
                }
            case .on(let t):
                if let start = openOff {
                    if t > start {
                        spans.append(DisplayOffSpan(start: start, end: t))
                    }
                    openOff = nil
                }
            }
        }

        // A trailing off with no on runs to the end of the log.
        if let start = openOff, logEnd > start {
            spans.append(DisplayOffSpan(start: start, end: logEnd))
        }
        return spans
    }

    // Pair Created with the next Released or TimedOut sharing a key.
    // Public so callers and tests can inspect the paired spans directly.
    public func assertionSpans(from log: ParsedLog, logEnd: Date) -> [AssertionSpan] {
        return buildAssertionSpans(log: log, logEnd: logEnd)
    }

    private func buildAssertionSpans(log: ParsedLog, logEnd: Date) -> [AssertionSpan] {
        let events = log.assertions.sorted { $0.time < $1.time }
        var open: [String: AssertionEvent] = [:]
        var spans: [AssertionSpan] = []

        func key(for e: AssertionEvent) -> String {
            if let id = e.id, !id.isEmpty {
                return id
            }
            return "\(e.pid)|\(e.type)|\(e.name)"
        }

        for e in events {
            let k = key(for: e)
            switch e.action {
            case .created:
                open[k] = e
            case .released, .timedOut, .clientDied:
                if let start = open[k] {
                    if e.time > start.time {
                        spans.append(AssertionSpan(start: start.time,
                                                   end: e.time,
                                                   process: start.process,
                                                   type: start.type,
                                                   name: start.name))
                    }
                    open.removeValue(forKey: k)
                }
                // A close with no open Created is dropped.
            }
        }

        // Any still-open Created clips to the end of the log.
        for (_, start) in open {
            if logEnd > start.time {
                spans.append(AssertionSpan(start: start.time,
                                           end: logEnd,
                                           process: start.process,
                                           type: start.type,
                                           name: start.name))
            }
        }
        return spans
    }

    // Percent of the last sample at or before t, or the first sample, or nil.
    public func chargeAt(_ t: Date, charges: [ChargeSample]) -> Int? {
        if charges.isEmpty {
            return nil
        }
        var result: Int? = nil
        for sample in charges {
            if sample.time <= t {
                result = sample.percent
            } else {
                break
            }
        }
        if let r = result {
            return r
        }
        // Nothing at or before t: fall back to the first sample.
        return charges.first?.percent
    }

    // Find where the window starts.
    private func resolveWindowStart(window: ReportWindow,
                                    logStart: Date,
                                    logEnd: Date,
                                    charges: [ChargeSample]) -> Date {
        switch window {
        case .all:
            return logStart
        case .hours(let n):
            let candidate = logEnd.addingTimeInterval(-Double(n) * 3600.0)
            return candidate < logStart ? logStart : candidate
        case .sinceLastUnplug:
            // Walk charge samples with a source, find the last ac -> battery flip.
            var lastUnplug: Date? = nil
            var prevSource: PowerSource? = nil
            for sample in charges {
                guard let src = sample.source else {
                    continue
                }
                if prevSource == .ac && src == .battery {
                    lastUnplug = sample.time
                }
                prevSource = src
            }
            return lastUnplug ?? logStart
        }
    }

    // Score each candidate: seconds of triple overlap, only if type prevents sleep.
    private func scoreCandidates(assertionSpans: [AssertionSpan],
                                 stateSpans: [StateSpan],
                                 displayOff: [DisplayOffSpan],
                                 windowStart: Date,
                                 windowEnd: Date,
                                 charges: [ChargeSample]) -> [CulpritCandidate] {
        // State spans that count as "should have been asleep".
        let activeStates = stateSpans.filter { $0.state == .awake || $0.state == .darkWake }

        var candidates: [CulpritCandidate] = []
        for span in assertionSpans {
            guard TimelineBuilder.systemSleepPreventingTypes.contains(span.type) else {
                continue
            }
            // Clip the assertion span to the window first.
            guard let (as0, as1) = clip(span.start, span.end, toStart: windowStart, toEnd: windowEnd) else {
                continue
            }

            var score: TimeInterval = 0
            for state in activeStates {
                guard let (st0, st1) = clip(state.start, state.end, toStart: as0, toEnd: as1) else {
                    continue
                }
                for off in displayOff {
                    guard let (o0, o1) = clip(off.start, off.end, toStart: st0, toEnd: st1) else {
                        continue
                    }
                    score += o1.timeIntervalSince(o0)
                }
            }

            if score > 0 {
                let startPct = chargeAt(as0, charges: charges)
                let endPct = chargeAt(as1, charges: charges)
                let drain = (startPct != nil && endPct != nil) ? (startPct! - endPct!) : 0
                candidates.append(CulpritCandidate(span: span,
                                                   overlapSeconds: score,
                                                   drainDuringSpan: drain))
            }
        }
        return candidates
    }

    // Every wake and dark wake in the window, with awake time and drain.
    private func buildWakes(log: ParsedLog,
                            windowStart: Date,
                            windowEnd: Date,
                            logEnd: Date,
                            charges: [ChargeSample]) -> [WakeStretch] {
        let events = log.powerEvents.sorted { $0.time < $1.time }
        var wakes: [WakeStretch] = []

        for (i, event) in events.enumerated() {
            let isWake: Bool
            let isDark: Bool
            switch event {
            case .wake: isWake = true; isDark = false
            case .darkWake: isWake = true; isDark = true
            case .sleep: isWake = false; isDark = false
            }
            if !isWake {
                continue
            }
            // Only wakes inside the window.
            if event.time < windowStart || event.time > windowEnd {
                continue
            }

            // Awake until the next sleep event, else the end of the log.
            var end = logEnd
            var j = i + 1
            while j < events.count {
                if case .sleep = events[j] {
                    end = events[j].time
                    break
                }
                j += 1
            }
            // Never count time past the window.
            if end > windowEnd {
                end = windowEnd
            }

            let seconds = end.timeIntervalSince(event.time)
            let startPct = chargeAt(event.time, charges: charges)
            let endPct = chargeAt(end, charges: charges)
            let drain = (startPct != nil && endPct != nil) ? (startPct! - endPct!) : 0

            wakes.append(WakeStretch(time: event.time,
                                     isDarkWake: isDark,
                                     reason: event.reason,
                                     awakeSeconds: seconds,
                                     drain: drain))
        }
        return wakes
    }

    // Intersect [a0,a1] with [b0,b1]. Nil if they do not overlap.
    private func clip(_ a0: Date, _ a1: Date, toStart b0: Date, toEnd b1: Date) -> (Date, Date)? {
        let start = a0 > b0 ? a0 : b0
        let end = a1 < b1 ? a1 : b1
        if end <= start {
            return nil
        }
        return (start, end)
    }
}
