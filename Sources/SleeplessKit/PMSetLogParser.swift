// Turns raw pmset log text into a ParsedLog.

import Foundation

public struct PMSetLogParser {

    public init() {}

    // Shared date format used across the whole tool.
    // en_US_POSIX keeps parsing stable no matter the user locale.
    public static func makeDateFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }

    // Compiled regexes, built once.
    private let lineRegex = try! NSRegularExpression(
        pattern: "^(\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2} [+-]\\d{4}) (.*)$")
    private let chargeRegex = try! NSRegularExpression(
        pattern: "Charge:\\s*(\\d+)%?")
    private let sleepReasonRegex = try! NSRegularExpression(
        pattern: "due to '([^']*)'")
    private let assertionRegex = try! NSRegularExpression(
        pattern: "^PID\\s+(\\d+)\\((.+?)\\)\\s+(Created|Released|TimedOut|ClientDied)\\s+(\\S+)\\s+\"([^\"]*)\"(?:\\s+(\\d{2}:\\d{2}:\\d{2}))?\\s*(?:id:(\\S+))?")

    private let formatter = PMSetLogParser.makeDateFormatter()

    public func parse(_ text: String) -> ParsedLog {
        var charges: [ChargeSample] = []
        var assertions: [AssertionEvent] = []
        var powerEvents: [PowerStateEvent] = []
        var displayEvents: [DisplayEvent] = []
        var ignored = 0

        // Split on newlines and walk every line.
        let lines = text.components(separatedBy: "\n")
        for rawLine in lines {
            // Drop trailing carriage return, keep the rest as is.
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            if line.isEmpty {
                continue
            }

            let full = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = lineRegex.firstMatch(in: line, options: [], range: full),
                  let tsRange = Range(match.range(at: 1), in: line),
                  let restRange = Range(match.range(at: 2), in: line) else {
                // Known non-event furniture (headers, footers, wrapped
                // continuation lines) is skipped without counting, so the
                // ignored count stays a real format-drift alarm.
                if !isKnownNoise(line) {
                    ignored += 1
                }
                continue
            }

            let tsString = String(line[tsRange])
            guard let time = formatter.date(from: tsString) else {
                // Timestamp shaped right but not a real date. Skip it.
                ignored += 1
                continue
            }

            let remainder = String(line[restRange])
            let (domain, message) = splitDomainAndMessage(remainder)

            // Charge rule runs on every parseable line, any domain.
            if let sample = chargeSample(from: message, time: time) {
                charges.append(sample)
            }

            switch domain {
            case "Sleep":
                // The Sleep domain logs two different transitions:
                // "Entering Sleep state" and "Entering DarkWake state".
                let reason = firstCapture(sleepReasonRegex, in: message) ?? ""
                if message.contains("Entering DarkWake state") {
                    powerEvents.append(.darkWake(time, reason: reason))
                } else {
                    powerEvents.append(.sleep(time, reason: reason))
                }
            case "Wake":
                let reason = wakeReason(from: message)
                powerEvents.append(.wake(time, reason: reason))
            case "DarkWake":
                let reason = wakeReason(from: message)
                powerEvents.append(.darkWake(time, reason: reason))
            case "Assertions":
                if let event = assertionEvent(from: message, time: time) {
                    assertions.append(event)
                }
                // Summary- lines simply do not match. That is fine.
            case "Notification":
                let lower = message.lowercased()
                if lower.contains("display is turned on") {
                    displayEvents.append(.on(time))
                } else if lower.contains("display is turned off") {
                    displayEvents.append(.off(time))
                }
            default:
                // Parseable but not an event we track.
                // Does not increment ignored, does not extend the window.
                break
            }
        }

        return ParsedLog(charges: charges,
                         assertions: assertions,
                         powerEvents: powerEvents,
                         displayEvents: displayEvents,
                         ignoredLineCount: ignored)
    }

    // Split the part after the timestamp into domain and message.
    // First tab splits them. No tab means first token is the domain.
    private func splitDomainAndMessage(_ remainder: String) -> (String, String) {
        if let tabIndex = remainder.firstIndex(of: "\t") {
            let domain = String(remainder[remainder.startIndex..<tabIndex])
                .trimmingCharacters(in: .whitespaces)
            let after = remainder.index(after: tabIndex)
            let message = String(remainder[after...])
            return (domain, message)
        }
        // No tab: first whitespace token is the domain, rest is message.
        let trimmed = remainder.drop(while: { $0 == " " })
        if let spaceIndex = trimmed.firstIndex(of: " ") {
            let domain = String(trimmed[trimmed.startIndex..<spaceIndex])
            let message = String(trimmed[trimmed.index(after: spaceIndex)...])
            return (domain, message)
        }
        return (String(trimmed), "")
    }

    // Pull a charge sample out of a message if it has one.
    // The percent sign is optional: Summary- lines print "Charge: 100".
    private func chargeSample(from message: String, time: Date) -> ChargeSample? {
        guard let percentText = firstCapture(chargeRegex, in: message),
              let percent = Int(percentText),
              (0...100).contains(percent) else {
            return nil
        }
        let lower = message.lowercased()
        let source: PowerSource?
        if lower.contains("using ac") {
            source = .ac
        } else if lower.contains("using batt") {
            source = .battery
        } else {
            source = nil
        }
        return ChargeSample(time: time, percent: percent, source: source)
    }

    // Wake and dark wake reason: text after "due to ", cut at whichever
    // comes first of ":" or " Using ". Older logs separate the reason with
    // a colon, Apple Silicon logs run straight into "Using BATT (Charge...".
    private func wakeReason(from message: String) -> String {
        guard let dueRange = message.range(of: "due to ") else {
            return ""
        }
        let tail = String(message[dueRange.upperBound...])
        var cut = tail.endIndex
        if let colon = tail.range(of: ":")?.lowerBound, colon < cut {
            cut = colon
        }
        if let using = tail.range(of: " Using ")?.lowerBound, using < cut {
            cut = using
        }
        var reason = String(tail[..<cut])
        while reason.hasSuffix("/") || reason.hasSuffix(" ") {
            reason = String(reason.dropLast())
        }
        return reason.trimmingCharacters(in: .whitespaces)
    }

    // Lines pmset prints that are not events and never will be:
    // table headers, boot stats, section UUIDs, wrapped continuations,
    // and the live-assertion footer.
    private func isKnownNoise(_ line: String) -> Bool {
        if let first = line.first, first == " " || first == "\t" {
            return true
        }
        let prefixes = [
            "DriverReason:",
            "Time stamp",
            "==========",
            "Sleep/Wakes since boot",
            "Total Sleep/Wakes",
            "UUID:",
            "PM ASL data store",
            "Assertion status",
            "Listed by owning process",
            "Kernel Assertions:",
        ]
        for prefix in prefixes where line.hasPrefix(prefix) {
            return true
        }
        return false
    }

    // Parse a single assertion line into an event, or nil if it does not match.
    private func assertionEvent(from message: String, time: Date) -> AssertionEvent? {
        let full = NSRange(message.startIndex..<message.endIndex, in: message)
        guard let m = assertionRegex.firstMatch(in: message, options: [], range: full) else {
            return nil
        }

        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: message) else {
                return nil
            }
            return String(message[rr])
        }

        guard let pidText = group(1), let pid = Int(pidText),
              let process = group(2),
              let actionText = group(3),
              let type = group(4),
              let name = group(5) else {
            return nil
        }

        let action: AssertionAction
        switch actionText {
        case "Created": action = .created
        case "Released": action = .released
        case "TimedOut": action = .timedOut
        case "ClientDied": action = .clientDied
        default: return nil
        }

        // Group 6 is an optional elapsed time we do not keep.
        // Group 7 is the optional id.
        let id = group(7)

        return AssertionEvent(time: time,
                              pid: pid,
                              process: process,
                              action: action,
                              type: type,
                              name: name,
                              id: id)
    }

    // Return the first capture group of the first match, or nil.
    private func firstCapture(_ regex: NSRegularExpression, in text: String) -> String? {
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let m = regex.firstMatch(in: text, options: [], range: full) else {
            return nil
        }
        let r = m.range(at: 1)
        guard r.location != NSNotFound, let rr = Range(r, in: text) else {
            return nil
        }
        return String(text[rr])
    }
}
