import AppKit
import PasteBackCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = AppController(limits: HistoryLimits())
        if !controller.start() {
            DebugLog.write("not started: Accessibility permission missing")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }
}
