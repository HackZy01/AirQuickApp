import Foundation
import OSLog

func check(_ value: @autoclosure () -> Bool, _ detail: String = "", line: Int = #line) {
    precondition(value(), detail.isEmpty ? "line \(line)" : "line \(line): \(detail)")
}

func parseJSON(_ raw: String) throws -> [String: Any] {
    let data = Data(raw.utf8)
    let object = try JSONSerialization.jsonObject(with: data)
    guard let dictionary = object as? [String: Any] else {
        preconditionFailure("expected JSON object: \(raw)")
    }
    return dictionary
}

let t0 = Date(timeIntervalSince1970: 1_700_000_000.123)
let t1 = Date(timeIntervalSince1970: 1_700_000_001.456)
let sampleEntries = [
    AirQuickLogs.Entry(date: t0, level: "INFO", category: "AirQuick", message: "first entry"),
    AirQuickLogs.Entry(date: t1, level: "ERROR", category: "Nearby", message: "second entry"),
]

let emptyReport = AirQuickLogs.report([], now: t1)
check(!emptyReport.isEmpty, "empty report should still contain header")

let report = AirQuickLogs.report(sampleEntries, now: t1)
guard let firstRange = report.range(of: "first entry"),
      let secondRange = report.range(of: "second entry") else {
    preconditionFailure("missing entries in report: \(report)")
}
check(firstRange.lowerBound < secondRange.lowerBound, "report must stay chronological")
check(report.contains("INFO") && report.contains("ERROR"), "report must include levels")
check(report.contains("AirQuick") && report.contains("Nearby"), "report must include categories")

let exportURL = try AirQuickLogs.export(sampleEntries, now: t0)
let exportDir = exportURL.deletingLastPathComponent()
defer { try? FileManager.default.removeItem(at: exportDir) }
check(exportDir.lastPathComponent == "LogExport", "unexpected export dir: \(exportDir.path)")
check(exportURL.lastPathComponent.hasPrefix("AirQuickApp-log-"), "unexpected filename: \(exportURL.lastPathComponent)")
check(exportURL.pathExtension == "txt", "unexpected extension: \(exportURL.pathExtension)")
let exportedText = try String(contentsOf: exportURL, encoding: .utf8)
check(exportedText.contains("first entry") && exportedText.contains("second entry"), "exported text mismatch")

let secondExportURL = try AirQuickLogs.export(sampleEntries, now: t1)
check(FileManager.default.fileExists(atPath: secondExportURL.path), "second export file missing")
let exportContents = try FileManager.default.contentsOfDirectory(atPath: exportDir.path)
check(exportContents == [secondExportURL.lastPathComponent], "prior export should be replaced: \(exportContents)")

let successJSON = try parseJSON(AirQuickLogs.eventJSON(.success(sampleEntries)))
check((successJSON["type"] as? String) == "logs", "type mismatch: \(successJSON)")
let jsonEntries = successJSON["entries"] as? [[String: Any]] ?? []
check(jsonEntries.count == 2, "entry count mismatch: \(jsonEntries)")
check((jsonEntries[0]["level"] as? String) == "INFO")
check((jsonEntries[0]["category"] as? String) == "AirQuick")
check((jsonEntries[0]["message"] as? String) == "first entry")
check(jsonEntries[0]["time"] as? Double != nil)
let timeText = jsonEntries[0]["timeText"] as? String ?? ""
check(timeText.count == 12 && timeText.contains(":") && timeText.contains("."), "unexpected timeText: \(timeText)")

let failureJSON = try parseJSON(AirQuickLogs.eventJSON(.failure(NSError(domain: "LogsTest", code: 7))))
check((failureJSON["type"] as? String) == "logs", "failure type mismatch: \(failureJSON)")
check((failureJSON["error"] as? String) == "log_unavailable", "failure error mismatch: \(failureJSON)")

let marker = "AirQuick-logs-test-\(UUID().uuidString)"
let logger = OSLog(subsystem: "com.yyyywaiwai.airquick", category: "LogsTest")
os_log("%{public}@", log: logger, type: .info, marker)

func fetchSync(timeout: TimeInterval = 30) throws -> [AirQuickLogs.Entry] {
    var fetchedResult: Result<[AirQuickLogs.Entry], Error>?
    AirQuickLogs.fetch { result in
        DispatchQueue.main.async { fetchedResult = result }
    }
    let deadline = Date().addingTimeInterval(timeout)
    while fetchedResult == nil && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    guard let fetchedResult else {
        preconditionFailure("AirQuickLogs.fetch timed out")
    }
    return try fetchedResult.get()
}

let fetchedEntries = try fetchSync()
check(fetchedEntries.count <= AirQuickLogs.maxEntries, "exceeded maxEntries")
check(fetchedEntries.contains { $0.message.contains(marker) && !$0.message.contains("<private>") },
      "public os_log marker not found in fetched entries (count=\(fetchedEntries.count))")

AirQuickLogs.clear()
let clearedEntries = try fetchSync()
check(clearedEntries.allSatisfy { !$0.message.contains(marker) }, "pre-clear entry must stay hidden")
check(clearedEntries.allSatisfy { !$0.message.contains("logs_cleared") }, "control marker must remain hidden")

let afterMarker = "AirQuick-logs-after-clear-\(UUID().uuidString)"
os_log("%{public}@", log: logger, type: .info, afterMarker)
let postClearEntries = try fetchSync()
check(postClearEntries.allSatisfy { !$0.message.contains(marker) && !$0.message.contains("logs_cleared") },
      "old and control entries must not reappear after clear")
check(postClearEntries.contains { $0.message.contains(afterMarker) },
      "post-clear entry missing after clear (count=\(postClearEntries.count))")

print("Logs tests passed: report, export replacement, JSON encoding, OSLogStore fetch & clear (entries=\(fetchedEntries.count)->\(postClearEntries.count))")
