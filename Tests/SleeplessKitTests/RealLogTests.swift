import XCTest
@testable import SleeplessKit

// Tests against a real Apple Silicon pmset log slice (2026-07-06 evening).
// This fixture is what actual output looks like, driver soup and all.
final class RealLogTests: XCTestCase {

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
        let url = Bundle.module.url(forResource: "applesilicon",
                                    withExtension: "log",
                                    subdirectory: "Fixtures")
        let unwrapped = try XCTUnwrap(url, "fixture not found")
        let text = try String(contentsOf: unwrapped, encoding: .utf8)
        return PMSetLogParser().parse(text)
    }

    func testCounts() throws {
        let log = try loadLog()
        XCTAssertEqual(log.charges.count, 57)
        XCTAssertEqual(log.assertions.count, 773)
        XCTAssertEqual(log.powerEvents.count, 29)
        // Headers, footers, and continuation lines are known noise,
        // so a clean parse of a real log ignores nothing.
        XCTAssertEqual(log.ignoredLineCount, 0)
    }

    func testAssertionSpans() throws {
        let log = try loadLog()
        let logEnd = try XCTUnwrap(log.logEnd)
        let spans = TimelineBuilder().assertionSpans(from: log, logEnd: logEnd)
        XCTAssertEqual(spans.count, 52)
    }

    func testWindowAndDrain() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        let expectedStart = date("2026-07-07 01:47:33 -0300")
        let expectedEnd = date("2026-07-07 04:06:12 -0300")
        XCTAssertEqual(timeline.windowStart.timeIntervalSince1970,
                       expectedStart.timeIntervalSince1970, accuracy: 0.5)
        XCTAssertEqual(timeline.windowEnd.timeIntervalSince1970,
                       expectedEnd.timeIntervalSince1970, accuracy: 0.5)
        XCTAssertEqual(timeline.windowEnd.timeIntervalSince(timeline.windowStart),
                       8319, accuracy: 0.5)

        XCTAssertEqual(timeline.startPercent, 81)
        XCTAssertEqual(timeline.endPercent, 51)
    }

    func testAllAwakeWindow() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)

        // The whole window is one awake stretch: the machine was in use.
        XCTAssertEqual(timeline.secondsByState[.awake] ?? 0, 8319, accuracy: 0.5)
        XCTAssertEqual(timeline.secondsByState[.asleep] ?? 0, 0, accuracy: 0.5)
        XCTAssertEqual(timeline.secondsByState[.darkWake] ?? 0, 0, accuracy: 0.5)
        XCTAssertEqual(timeline.drainByState[.awake] ?? 0, 30)
    }

    func testNoGarbageWakeReasons() throws {
        let log = try loadLog()
        for event in log.powerEvents {
            let reason = event.reason
            XCTAssertFalse(reason.contains("Using"),
                           "reason leaked power source text: \(reason)")
            XCTAssertFalse(reason.contains("Charge"),
                           "reason leaked charge text: \(reason)")
        }
    }

    func testInUseNightGetsNoCulprit() throws {
        let log = try loadLog()
        let timeline = TimelineBuilder().build(from: log, window: .sinceLastUnplug)
        let report = Report(timeline: timeline, windowLabel: "since last unplug")

        // The display was on and the machine was in use, so no assertion
        // should clear the culprit bar. Below threshold means noise.
        if let top = report.groupedCulprits().first {
            XCTAssertLessThan(top.totalOverlap, Report.culpritThresholdSeconds)
        }
        let text = report.rendered()
        XCTAssertTrue(text.contains("main culprit: none"),
                      "an in-use night must not name a culprit")
        XCTAssertTrue(text.contains("drained 30%"))
    }
}
