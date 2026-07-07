// Turns a Timeline into a plain text report.

import Foundation

public struct Report {
    public let windowLabel: String
    public let windowStart: Date
    public let windowEnd: Date
    public let durationSeconds: TimeInterval
    public let startPercent: Int?
    public let endPercent: Int?
    public let totalDrain: Int?
    public let secondsByState: [SleepState: TimeInterval]
    public let drainByState: [SleepState: Int]
    public let culprit: CulpritCandidate?
    public let runnerUps: [CulpritCandidate]
    public let wakes: [WakeStretch]
    public let ignoredLineCount: Int

    public init(timeline: Timeline, windowLabel: String) {
        self.windowLabel = windowLabel
        self.windowStart = timeline.windowStart
        self.windowEnd = timeline.windowEnd
        self.durationSeconds = timeline.windowEnd.timeIntervalSince(timeline.windowStart)
        self.startPercent = timeline.startPercent
        self.endPercent = timeline.endPercent
        if let s = timeline.startPercent, let e = timeline.endPercent {
            self.totalDrain = s - e
        } else {
            self.totalDrain = nil
        }
        self.secondsByState = timeline.secondsByState
        self.drainByState = timeline.drainByState
        self.culprit = timeline.culprit
        self.runnerUps = timeline.runnerUps
        self.wakes = timeline.wakes
        self.ignoredLineCount = timeline.ignoredLineCount
    }

    // Short clock time like 23:05.
    private func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    // Full stamp like 2026-07-05 21:58.
    private func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    // Duration as Xh Ym, or Ym Zs under an hour.
    public func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total >= 3600 {
            let h = total / 3600
            let m = (total % 3600) / 60
            return "\(h)h \(m)m"
        }
        let m = total / 60
        let s = total % 60
        return "\(m)m \(s)s"
    }

    public func rendered() -> String {
        var out = ""
        out += "sleepless report\n"

        let dur = duration(durationSeconds)
        out += "window: \(windowLabel)  \(stamp(windowStart)) -> \(stamp(windowEnd))  (\(dur))\n"

        let startStr = startPercent.map { "\($0)%" } ?? "?"
        let endStr = endPercent.map { "\($0)%" } ?? "?"
        if let d = totalDrain {
            out += "battery: \(startStr) -> \(endStr)  (drained \(d)%)\n"
        } else {
            out += "battery: \(startStr) -> \(endStr)\n"
        }
        out += "\n"

        out += stateLine("asleep", .asleep)
        out += stateLine("awake", .awake)
        out += stateLine("dark wake", .darkWake, tag: "  <- should have been asleep")
        out += "\n"

        if let c = culprit {
            out += "main culprit: \(c.span.process)\n"
            out += "  held \(c.span.type) \"\(c.span.name)\"\n"
            let overlap = duration(c.overlapSeconds)
            out += "  \(stamp(c.span.start)) -> \(stamp(c.span.end))  (\(overlap) awake while the lid was shut, \(c.drainDuringSpan)% drained)\n"
            if !runnerUps.isEmpty {
                out += "\n"
                out += "runner ups:\n"
                for r in runnerUps {
                    out += "  \(r.span.process)  \(r.span.type)  \(duration(r.overlapSeconds))\n"
                }
            }
            out += "\n"
        } else {
            out += "main culprit: none found\n\n"
        }

        if wakes.isEmpty {
            out += "wakes: none\n"
        } else {
            out += "wakes:\n"
            for w in wakes {
                let kind = w.isDarkWake ? "dark wake" : "wake     "
                let awake = duration(w.awakeSeconds)
                out += "  \(clock(w.time)) \(kind)  \(w.reason)  awake \(awake)  -\(w.drain)%\n"
            }
        }

        if ignoredLineCount > 0 {
            out += "\n"
            out += "(\(ignoredLineCount) lines could not be parsed)\n"
        }

        return out
    }

    // One state summary row.
    private func stateLine(_ label: String, _ state: SleepState, tag: String = "") -> String {
        let seconds = secondsByState[state] ?? 0
        let drain = drainByState[state] ?? 0
        let padded = label.padding(toLength: 10, withPad: " ", startingAt: 0)
        return "\(padded)  \(duration(seconds))  drained \(drain)%\(tag)\n"
    }
}
