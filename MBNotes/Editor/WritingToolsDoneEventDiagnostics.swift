import Foundation

/// Opt-in handler evidence; does not observe or modify contact delivery.
@MainActor
enum WritingToolsDoneEventDiagnostics {
    private static var recordCount = 0
    static func record(_ event: String) {
        let arguments = ProcessInfo.processInfo.arguments
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"), arguments.contains("-captureTextDoneEvents"),
              recordCount < 32 else { return }
        recordCount += 1
        print("[Writing Tools Done events] record=\(recordCount) uptime=\(ProcessInfo.processInfo.systemUptime) event=\(event)")
    }
}
