import XCTest
@testable import SleeplessKit

final class TimelineTests: XCTestCase {

    private func makeFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }

    private func date(_ s: String) -> Date {
        return makeFormatter().date(from: s)!
    }

    private func loadLog() throws -> ParsedLog {
        let url = Bundle.module.url(forResource: "synthetic",
                                    withExtension: "log",
                                    subdirectory: "Fixtures")
        let unwrapped = try XCTUnwrap(url, "fixture not found")
        let text = try String(contentsOf: unwrapped, encoding: .utf8)
        return PMSetLogParser().parse(text)
    }

    func testWindowSinceLastUnplug() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        let expectedStart = date("2026-07-05 21:58:03 -0300")
        let expectedEnd = date("2026-07-06 08:30:00 -0300")

        XCTAssertEqual(timeline.windowStart.timeIntervalSince1970,
                       expectedStart.timeIntervalSince1970, accuracy: 0.5)
        XCTAssertEqual(timeline.windowEnd.timeIntervalSince1970,
                       expectedEnd.timeIntervalSince1970, accuracy: 0.5)

        let duration = timeline.windowEnd.timeIntervalSince(timeline.windowStart)
        XCTAssertEqual(duration, 37917, accuracy: 0.5)
    }

    func testStartAndEndPercent() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        XCTAssertEqual(timeline.startPercent, 100)
        XCTAssertEqual(timeline.endPercent, 62)

        let report = Report(timeline: timeline, windowLabel: "since last unplug")
        XCTAssertEqual(report.totalDrain, 38)
    }

    func testStateSeconds() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        XCTAssertEqual(timeline.secondsByState[.awake] ?? 0, 5747, accuracy: 0.5)
        XCTAssertEqual(timeline.secondsByState[.asleep] ?? 0, 15555, accuracy: 0.5)
        XCTAssertEqual(timeline.secondsByState[.darkWake] ?? 0, 16615, accuracy: 0.5)
    }

    func testStateDrains() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        XCTAssertEqual(timeline.drainByState[.awake] ?? 0, 13)
        XCTAssertEqual(timeline.drainByState[.asleep] ?? 0, 2)
        XCTAssertEqual(timeline.drainByState[.darkWake] ?? 0, 23)
    }

    func testCulprit() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        let culprit = try XCTUnwrap(timeline.culprit)
        XCTAssertEqual(culprit.span.process, "sharingd")
        XCTAssertEqual(culprit.span.type, "PreventSystemSleep")
        XCTAssertEqual(culprit.overlapSeconds, 16581, accuracy: 0.5)
        XCTAssertEqual(culprit.drainDuringSpan, 22)
    }

    func testBackupdCandidateScore() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        // backupd is a runner up, not the main culprit.
        let backupd = timeline.runnerUps.first { $0.span.process == "backupd" }
        let candidate = try XCTUnwrap(backupd, "backupd should be scored")
        XCTAssertEqual(candidate.span.type, "BackgroundTask")
        XCTAssertEqual(candidate.overlapSeconds, 798, accuracy: 0.5)
    }

    func testAssertionSpanCount() throws {
        let log = try loadLog()
        let logEnd = try XCTUnwrap(log.logEnd)

        // Five paired spans: two darkwakelinger, sharingd, backupd,
        // and WindowServer UserIsActive open and clipped to logEnd.
        let spans = TimelineBuilder().assertionSpans(from: log, logEnd: logEnd)
        XCTAssertEqual(spans.count, 5)

        // sharingd and backupd are the two that prevent system sleep.
        let timeline = TimelineBuilder().build(from: log, window: .all)
        var scoredProcesses: Set<String> = []
        if let c = timeline.culprit { scoredProcesses.insert(c.span.process) }
        for r in timeline.runnerUps { scoredProcesses.insert(r.span.process) }
        XCTAssertTrue(scoredProcesses.contains("sharingd"))
        XCTAssertTrue(scoredProcesses.contains("backupd"))
    }

    func testWakeList() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        // Two wakes in the window: dark wake at 23:05 and real wake at 07:58.
        XCTAssertEqual(timeline.wakes.count, 2)

        let dark = timeline.wakes.first { $0.isDarkWake }
        let real = timeline.wakes.first { !$0.isDarkWake }

        let darkWake = try XCTUnwrap(dark)
        XCTAssertEqual(darkWake.reason, "RTC.Alarm/Maintenance")

        let realWake = try XCTUnwrap(real)
        XCTAssertEqual(realWake.reason, "EC.LidOpen/HID Activity")
    }
}
