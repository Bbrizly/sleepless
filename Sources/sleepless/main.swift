// Command line entry point for sleepless.

import Foundation
import SleeplessKit

func printUsage() {
    let usage = """
    sleepless: find out why your Mac did not sleep and what drained the battery.

    usage:
      sleepless [--file <path>] [--window <lastcharge|24h|48h|7d|all>]

    options:
      --file <path>    read a saved pmset log instead of running pmset
      --window <w>     which slice to report on (default lastcharge)
                       lastcharge, 24h, 48h, 7d, all
      --help           show this help

    with no --file, sleepless runs: pmset -g log
    """
    print(usage)
}

// Map the window flag to a ReportWindow and a label.
func parseWindow(_ raw: String) -> (ReportWindow, String)? {
    switch raw {
    case "lastcharge": return (.sinceLastUnplug, "since last unplug")
    case "24h": return (.hours(24), "last 24h")
    case "48h": return (.hours(48), "last 48h")
    case "7d": return (.hours(24 * 7), "last 7 days")
    case "all": return (.all, "whole log")
    default: return nil
    }
}

// Read the whole pmset log by running the tool.
func readPmsetLog() throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["-g", "log"]

    let pipe = Pipe()
    process.standardOutput = pipe

    try process.run()
    // Drain the pipe before waiting so a big log cannot deadlock.
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return String(data: data, encoding: .utf8) ?? ""
}

func run() throws -> Int32 {
    let args = Array(CommandLine.arguments.dropFirst())

    var filePath: String? = nil
    var windowRaw = "lastcharge"

    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--help", "-h":
            printUsage()
            return 0
        case "--file":
            guard i + 1 < args.count else {
                FileHandle.standardError.write(Data("error: --file needs a path\n".utf8))
                return 1
            }
            filePath = args[i + 1]
            i += 2
            continue
        case "--window":
            guard i + 1 < args.count else {
                FileHandle.standardError.write(Data("error: --window needs a value\n".utf8))
                return 1
            }
            windowRaw = args[i + 1]
            i += 2
            continue
        default:
            FileHandle.standardError.write(Data("error: unknown argument \(arg)\n".utf8))
            printUsage()
            return 1
        }
    }

    guard let (window, label) = parseWindow(windowRaw) else {
        FileHandle.standardError.write(Data("error: unknown window \(windowRaw)\n".utf8))
        return 1
    }

    let text: String
    if let path = filePath {
        text = try String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
    } else {
        text = try readPmsetLog()
    }

    let parser = PMSetLogParser()
    let log = parser.parse(text)

    if log.powerEvents.isEmpty && log.charges.isEmpty {
        FileHandle.standardError.write(Data("no power events or charge samples found in the log\n".utf8))
        return 1
    }

    let builder = TimelineBuilder()
    let timeline = builder.build(from: log, window: window)
    let report = Report(timeline: timeline, windowLabel: label)
    print(report.rendered())
    return 0
}

do {
    let code = try run()
    exit(code)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
