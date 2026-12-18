import Foundation

/// Opt-in handler/binding markers without error content or presentation changes.
@MainActor
enum WriteErrorOKEventDiagnostics {
    private static var count = 0
    static func record(_ event: String, errorPresent: Bool) {
        let arguments = ProcessInfo.processInfo.arguments
        guard count < 32,
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"), arguments.contains("-captureWriteErrorOKEvents") else { return }
        count += 1
        print("[Write error OK events] record=\(count) uptime=\(ProcessInfo.processInfo.systemUptime) event=\(event) errorPresent=\(errorPresent ? 1 : 0)")
    }
}
