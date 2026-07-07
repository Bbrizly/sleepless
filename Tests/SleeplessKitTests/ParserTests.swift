import XCTest
@testable import SleeplessKit

final class ParserTests: XCTestCase {

    // Same formatter the parser uses, for building expected dates.
    private func makeFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }

    private func date(_ s: String) -> Date {
        return makeFormatter().date(from: s)!
    }

    private func loadFixture() throws -> String {
        let url = Bundle.module.url(forResource: "synthetic",
                                    withExtension: "log",
                                    subdirectory: "Fixtures")
        let unwrapped = try XCTUnwrap(url, "fixture not found")
        return try String(contentsOf: unwrapped, encoding: .utf8)
    }

    func testCounts() throws {
        let text = try loadFixture()
        let log = PMSetLogParser().parse(text)

        XCTAssertEqual(log.charges.count, 16)
        XCTAssertEqual(log.assertions.count, 9)
        XCTAssertEqual(log.powerEvents.count, 4)
        XCTAssertEqual(log.ignoredLineCount, 0)
    }

    func testReasons() throws {
        let text = try loadFixture()
        let log = PMSetLogParser().parse(text)

        var sleepReasons: [String] = []
        var wakeReason: String? = nil
        var darkReason: String? = nil

        for e in log.powerEvents {
            switch e {
            case .sleep(_, let r): sleepReasons.append(r)
            case .wake(_, let r): wakeReason = r
            case .darkWake(_, let r): darkReason = r
            }
        }

        XCTAssertTrue(sleepReasons.contains("Clamshell Sleep"))
        XCTAssertTrue(sleepReasons.contains("Maintenance Sleep"))
        XCTAssertEqual(wakeReason, "EC.LidOpen/HID Activity")
        XCTAssertEqual(darkReason, "RTC.Alarm/Maintenance")
    }

    func testLogEndDoesNotIncludeHibernateStats() throws {
        let text = try loadFixture()
        let log = PMSetLogParser().parse(text)

        let expected = date("2026-07-06 08:30:00 -0300")
        let end = try XCTUnwrap(log.logEnd)
        XCTAssertEqual(end.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 0.5)
    }

    func testChargeVariantsParsed() throws {
        let text = try loadFixture()
        let log = PMSetLogParser().parse(text)

        // The "Charge:91%" no-space variant should be captured.
        let hasNoSpace = log.charges.contains { $0.percent == 91 }
        XCTAssertTrue(hasNoSpace)

        // Batt(Charge: 88%) style should be captured too.
        let has88 = log.charges.contains { $0.percent == 88 && $0.source == .battery }
        XCTAssertTrue(has88)

        // AC source should be detected.
        let hasAC = log.charges.contains { $0.source == .ac }
        XCTAssertTrue(hasAC)
    }
}
