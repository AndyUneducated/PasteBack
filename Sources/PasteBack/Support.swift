import Foundation

/// A value guarded by a lock, for the few fields shared between threads.
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ new: Value) { lock.lock(); value = new; lock.unlock() }
    @discardableResult
    func mutate<R>(_ body: (inout Value) -> R) -> R { lock.lock(); defer { lock.unlock() }; return body(&value) }
}

/// Optional diagnostic log, enabled with `--debug-log <path>`. It records
/// events and sizes only, never clipboard or document content.
enum DebugLog {
    private static let handle: FileHandle? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--debug-log"), i + 1 < args.count else { return nil }
        FileManager.default.createFile(atPath: args[i + 1], contents: nil)
        return FileHandle(forWritingAtPath: args[i + 1])
    }()
    private static let lock = NSLock()
    private static let start = Date()

    static var isEnabled: Bool { handle != nil }

    static func write(_ message: @autoclosure () -> String) {
        guard let handle else { return }
        let line = "[\(Int(Date().timeIntervalSince(start) * 1000))ms] \(message())\n"
        lock.lock(); defer { lock.unlock() }
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
    }
}
