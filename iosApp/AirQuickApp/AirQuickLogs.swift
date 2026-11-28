import Foundation
import OSLog
import os
#if canImport(UIKit)
import UIKit
#endif

/// Reads this process's unified-log entries (os_log, Nearby SDK) since launch.
enum AirQuickLogs {
    static let maxEntries = 3000
    private static let queue = DispatchQueue(label: "com.yyyywaiwai.AirQuickApp.logs", qos: .userInitiated)
    private static let stateLock = NSLock()
    private static let controlSubsystem = "com.yyyywaiwai.AirQuickApp"
    private static let controlCategory = "log-control"
    private static let controlLog = OSLog(subsystem: controlSubsystem, category: controlCategory)
    private static var clearSequence: UInt64 = 0
    private static var activeClearMarker: String?
    private static var clearRequestedAt: Date?

    struct Entry {
        let date: Date
        let level: String
        let category: String
        let message: String
    }

    static func clear() {
        let marker: String
        stateLock.lock()
        clearSequence &+= 1
        marker = "AirQuickApp: logs_cleared seq=\(clearSequence)"
        activeClearMarker = marker
        clearRequestedAt = Date()
        stateLock.unlock()
        os_log("%{public}@", log: controlLog, type: .default, marker)
    }

    private static func currentClearState() -> (marker: String?, requestedAt: Date?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (activeClearMarker, clearRequestedAt)
    }

    static func fetch(completion: @escaping (Result<[Entry], Error>) -> Void) {
        queue.async {
            let initial = currentClearState()
            let first = Result { try read(marker: initial.marker, requestedAt: initial.requestedAt) }
            let latest = currentClearState()
            if latest.marker != initial.marker {
                completion(Result { try read(marker: latest.marker, requestedAt: latest.requestedAt) })
            } else {
                completion(first)
            }
        }
    }

    private static func read(marker: String?, requestedAt: Date?) throws -> [Entry] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let processStart = Date(timeIntervalSince1970: ProcessInfo.processInfo.processStartTime - 1)
        // Seek slightly before clearRequestedAt to tolerate OSLog/wallclock skew, then reset on the control marker.
        let seekDate = requestedAt.map { max(processStart, $0.addingTimeInterval(-5)) } ?? processStart
        let start = store.position(date: seekDate)
        var entries: [Entry] = []
        entries.reserveCapacity(512)
        var seenMarker = marker == nil
        var earliestDate: Date?
        for case let log as OSLogEntryLog in try store.getEntries(at: start) {
            if earliestDate == nil { earliestDate = log.date }
            if log.subsystem == controlSubsystem && log.category == controlCategory {
                if let marker, log.composedMessage == marker {
                    entries.removeAll(keepingCapacity: true)
                    seenMarker = true
                }
                continue
            }
            let category = log.subsystem.isEmpty ? log.sender : "\(log.subsystem)/\(log.category)"
            entries.append(Entry(date: log.date, level: level(log.level), category: category, message: log.composedMessage))
            if entries.count > maxEntries * 2 { entries.removeFirst(entries.count - maxEntries) }
        }
        if let requestedAt, !seenMarker {
            let wrappedPastClear = earliestDate.map { $0 > requestedAt.addingTimeInterval(2) } ?? false
            if !wrappedPastClear { return [] }
        }
        return Array(entries.suffix(maxEntries))
    }

    private static func level(_ level: OSLogEntryLog.Level) -> String {
        switch level {
        case .debug: return "debug"
        case .info: return "info"
        case .notice: return "notice"
        case .error: return "error"
        case .fault: return "fault"
        default: return "default"
        }
    }

    static func eventJSON(_ result: Result<[Entry], Error>) -> String {
        var object: [String: Any] = ["type": "logs"]
        switch result {
        case .success(let entries):
            let displayTime = DateFormatter()
            displayTime.locale = Locale(identifier: "en_US_POSIX")
            displayTime.dateFormat = "HH:mm:ss.SSS"
            object["entries"] = entries.map {
                [
                    "time": $0.date.timeIntervalSince1970 * 1000,
                    "timeText": displayTime.string(from: $0.date),
                    "level": $0.level,
                    "category": $0.category,
                    "message": $0.message,
                ] as [String: Any]
            }
        case .failure:
            object["entries"] = [[String: Any]]()
            object["error"] = "log_unavailable"
        }
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{\"type\":\"logs\",\"entries\":[]}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Writes a plain-text report into a dedicated temporary directory and returns its URL.
    static func export(_ entries: [Entry], now: Date = Date()) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("LogExport", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let url = directory.appendingPathComponent("AirQuickApp-log-\(stamp.string(from: now)).txt")
        try report(entries, now: now).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func report(_ entries: [Entry], now: Date = Date()) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let time = ISO8601DateFormatter()
        time.timeZone = .current
        time.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        #if canImport(UIKit)
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion) / \(modelIdentifier())"
        #else
        let system = "macOS \(ProcessInfo.processInfo.operatingSystemVersionString) / \(modelIdentifier())"
        #endif
        var lines = [
            "AirQuickApp \(info["CFBundleShortVersionString"] as? String ?? "?") (build \(info["CFBundleVersion"] as? String ?? "?"))",
            system,
            "Exported: \(time.string(from: now))",
            "Entries: \(entries.count)",
            "",
        ]
        lines += entries.map { "\(time.string(from: $0.date)) [\($0.level)] \($0.category): \($0.message)" }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func modelIdentifier() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

private extension ProcessInfo {
    /// Process start time (seconds since 1970) from the kernel; falls back to 10 minutes ago.
    var processStartTime: TimeInterval {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 - 600 }
        let start = info.kp_proc.p_starttime
        return TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000
    }
}
