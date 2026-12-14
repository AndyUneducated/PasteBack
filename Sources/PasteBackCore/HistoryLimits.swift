/// User-adjustable history limits. Values outside the fixed bounds are clamped.
public struct HistoryLimits: Equatable, Sendable {
    public var maxEntries: Int
    public var maxItemBytes: Int
    public var maxTotalBytes: Int

    public static let megabyte = 1 << 20
    public static let entryBounds = 5...100
    public static let itemBytesBounds = megabyte...(100 * megabyte)
    public static let totalBytesBounds = (50 * megabyte)...(1024 * megabyte)

    public static let entryChoices = [5, 10, 20, 50, 100]
    public static let itemChoicesMB = [1, 5, 20, 50, 100]
    public static let totalChoicesMB = [50, 100, 200, 500, 1024]

    public init(maxEntries: Int = 20,
                maxItemBytes: Int = 20 * megabyte,
                maxTotalBytes: Int = 200 * megabyte) {
        self.maxEntries = maxEntries
        self.maxItemBytes = maxItemBytes
        self.maxTotalBytes = maxTotalBytes
    }

    /// Returns the limits forced into their bounds, with the per-item limit
    /// never larger than the total limit.
    public func clamped() -> HistoryLimits {
        func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
        var l = self
        l.maxEntries = clamp(maxEntries, Self.entryBounds)
        l.maxTotalBytes = clamp(maxTotalBytes, Self.totalBytesBounds)
        l.maxItemBytes = min(clamp(maxItemBytes, Self.itemBytesBounds), l.maxTotalBytes)
        return l
    }
}
