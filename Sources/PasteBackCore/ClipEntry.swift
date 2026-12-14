import Foundation

/// One clipboard history entry: plain text plus optional rich representations
/// (RTF, RTFD, HTML, URL) keyed by pasteboard type identifier.
public struct ClipEntry: Equatable, Sendable {
    public let plainText: String
    public let richReps: [String: Data]

    public init(plainText: String, richReps: [String: Data] = [:]) {
        self.plainText = plainText
        self.richReps = richReps
    }

    /// Bytes this entry occupies: UTF-8 text plus every stored representation.
    public var byteSize: Int {
        plainText.utf8.count + richReps.values.reduce(0) { $0 + $1.count }
    }

    /// True when the text is empty or consists only of whitespace and newlines.
    public var isBlank: Bool {
        plainText.allSatisfy { $0.isWhitespace || $0.isNewline }
    }
}
