// Core value types parsed out of a pmset log.

import Foundation

// Where the machine drew power at a given moment.
public enum PowerSource {
    case ac
    case battery
}

// One battery percent reading at a point in time.
public struct ChargeSample {
    public let time: Date
    public let percent: Int
    public let source: PowerSource?

    public init(time: Date, percent: Int, source: PowerSource?) {
        self.time = time
        self.percent = percent
        self.source = source
    }
}

// What happened to a power assertion.
public enum AssertionAction {
    case created
    case released
    case timedOut
    case clientDied
}

// One assertion line: a process saying "keep the system up".
public struct AssertionEvent {
    public let time: Date
    public let pid: Int
    public let process: String
    public let action: AssertionAction
    public let type: String
    public let name: String
    public let id: String?

    public init(time: Date, pid: Int, process: String, action: AssertionAction, type: String, name: String, id: String?) {
        self.time = time
        self.pid = pid
        self.process = process
        self.action = action
        self.type = type
        self.name = name
        self.id = id
    }
}

// Sleep, wake, or dark wake transitions.
public enum PowerStateEvent {
    case sleep(Date, reason: String)
    case wake(Date, reason: String)
    case darkWake(Date, reason: String)

    // The moment this event happened.
    public var time: Date {
        switch self {
        case .sleep(let t, _): return t
        case .wake(let t, _): return t
        case .darkWake(let t, _): return t
        }
    }

    // Human readable reason string.
    public var reason: String {
        switch self {
        case .sleep(_, let r): return r
        case .wake(_, let r): return r
        case .darkWake(_, let r): return r
        }
    }
}

// Display backlight going on or off.
public enum DisplayEvent {
    case on(Date)
    case off(Date)

    public var time: Date {
        switch self {
        case .on(let t): return t
        case .off(let t): return t
        }
    }
}

// Everything the parser pulled out of one log.
public struct ParsedLog {
    public let charges: [ChargeSample]
    public let assertions: [AssertionEvent]
    public let powerEvents: [PowerStateEvent]
    public let displayEvents: [DisplayEvent]
    public let ignoredLineCount: Int

    public init(charges: [ChargeSample],
                assertions: [AssertionEvent],
                powerEvents: [PowerStateEvent],
                displayEvents: [DisplayEvent],
                ignoredLineCount: Int) {
        self.charges = charges
        self.assertions = assertions
        self.powerEvents = powerEvents
        self.displayEvents = displayEvents
        self.ignoredLineCount = ignoredLineCount
    }

    // All timestamps that count toward the log window.
    private var allTimes: [Date] {
        var times: [Date] = []
        times.append(contentsOf: charges.map { $0.time })
        times.append(contentsOf: assertions.map { $0.time })
        times.append(contentsOf: powerEvents.map { $0.time })
        times.append(contentsOf: displayEvents.map { $0.time })
        return times
    }

    // Earliest captured timestamp, or nil if nothing was captured.
    public var logStart: Date? {
        return allTimes.min()
    }

    // Latest captured timestamp, or nil if nothing was captured.
    public var logEnd: Date? {
        return allTimes.max()
    }
}
