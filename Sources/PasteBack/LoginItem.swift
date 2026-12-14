import ServiceManagement

/// "Launch at Login", backed by the system's login-item service.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns false when the system refused the change.
    @discardableResult
    static func setEnabled(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            DebugLog.write("login item change failed: \(error.localizedDescription)")
            return false
        }
    }
}
