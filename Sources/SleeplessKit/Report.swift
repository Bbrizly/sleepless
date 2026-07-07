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

        let groups = groupedCulprits()
        if let top = groups.first, top.totalOverlap >= Report.culpritThresholdSeconds {
            out += "main culprit: \(top.process)\n"
            out += "  held \(top.longest.span.type) \"\(top.longest.span.name)\"\n"
            if top.spanCount > 1 {
                out += "  kept the Mac awake \(duration(top.totalOverlap)) across \(top.spanCount) stretches, longest:\n"
            }
            let c = top.longest
            out += "  \(stamp(c.span.start)) -> \(stamp(c.span.end))  (\(duration(c.overlapSeconds)) awake with the display off, \(c.drainDuringSpan)% drained)\n"
            let rest = groups.dropFirst().prefix(3)
            if !rest.isEmpty {
                out += "\n"
                out += "runner ups:\n"
                for g in rest {
                    out += "  \(g.process)  \(duration(g.totalOverlap)) total\n"
                }
            }
            out += "\n"
        } else {
            out += "main culprit: none. nothing held the Mac awake long enough to matter.\n\n"
        }

        let significant = wakes.filter { $0.awakeSeconds >= 120 }
        let brief = wakes.filter { $0.awakeSeconds < 120 }
        if wakes.isEmpty {
            out += "wakes: none\n"
        } else {
            out += "wakes:\n"
            for w in significant.prefix(12) {
                let kind = w.isDarkWake ? "dark wake" : "wake     "
                let awake = duration(w.awakeSeconds)
                out += "  \(clock(w.time)) \(kind)  \(shortReason(w.reason))  awake \(awake)  -\(w.drain)%\n"
            }
            if significant.count > 12 {
                out += "  (\(significant.count - 12) more)\n"
            }
            if !brief.isEmpty {
                let total = brief.reduce(0.0) { $0 + $1.awakeSeconds }
                out += "  plus \(brief.count) brief maintenance wakes (total \(duration(total)))\n"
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

    // Below this, a "culprit" is maintenance noise, not a verdict.
    public static let culpritThresholdSeconds: TimeInterval = 300

    // One process often holds dozens of short assertions.
    // Group them so powerd does not fill the report nine times.
    public struct GroupedCulprit {
        public let process: String
        public let totalOverlap: TimeInterval
        public let spanCount: Int
        public let longest: CulpritCandidate
    }

    public func groupedCulprits() -> [GroupedCulprit] {
        var all: [CulpritCandidate] = []
        if let c = culprit {
            all.append(c)
        }
        all.append(contentsOf: runnerUps)

        var byProcess: [String: [CulpritCandidate]] = [:]
        for c in all {
            byProcess[c.span.process, default: []].append(c)
        }

        var groups: [GroupedCulprit] = []
        for (process, cands) in byProcess {
            guard let longest = cands.max(by: { $0.overlapSeconds < $1.overlapSeconds }) else {
                continue
            }
            let total = cands.reduce(0.0) { $0 + $1.overlapSeconds }
            groups.append(GroupedCulprit(process: process,
                                         totalOverlap: total,
                                         spanCount: cands.count,
                                         longest: longest))
        }
        groups.sort { $0.totalOverlap > $1.totalOverlap }
        return groups
    }

    // Wake reasons on Apple Silicon are driver soup like
    // "NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService".
    // The part after the last slash is the human part. Cap the length.
    private func shortReason(_ reason: String) -> String {
        var text = reason
        if let slash = reason.range(of: "/", options: .backwards) {
            let tail = String(reason[slash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty {
                text = tail
            }
        }
        if text.count > 60 {
            text = String(text.prefix(57)) + "..."
        }
        return text
    }
}
