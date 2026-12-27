/// Lines up free topics, or spaces them evenly.
public enum TopicArrangement: CaseIterable, Sendable {
    case left, center, right, top, middle, bottom, spreadAcross, spreadDown

    public var isSpread: Bool { self == .spreadAcross || self == .spreadDown }
    /// Two topics are always evenly spaced.
    public var minimumCount: Int { isSpread ? 3 : 2 }

    /// New centres of the topics with these frames.
    public func centers(of frames: [String: LayoutRect]) -> [String: LayoutPoint] {
        var centers = frames.mapValues(\.center)
        guard frames.count >= minimumCount, let minX = frames.values.map(\.minX).min(), let maxX = frames.values.map(\.maxX).max(),
              let minY = frames.values.map(\.minY).min(), let maxY = frames.values.map(\.maxY).max() else { return centers }
        for (id, frame) in frames {
            switch self {
            case .left: centers[id]?.x = minX + frame.size.width / 2
            case .center: centers[id]?.x = (minX + maxX) / 2
            case .right: centers[id]?.x = maxX - frame.size.width / 2
            case .top: centers[id]?.y = minY + frame.size.height / 2
            case .middle: centers[id]?.y = (minY + maxY) / 2
            case .bottom: centers[id]?.y = maxY - frame.size.height / 2
            case .spreadAcross, .spreadDown: break
            }
        }
        // The outermost two stay; the gaps between all become the same.
        if self == .spreadAcross {
            let row = frames.sorted { ($0.value.center.x, $0.key) < ($1.value.center.x, $1.key) }
            let first = row[0].value, last = row[row.count - 1].value
            let gap = (last.maxX - first.minX - row.reduce(0) { $0 + $1.value.size.width }) / Double(row.count - 1)
            var x = first.minX
            for (id, frame) in row { centers[id]?.x = x + frame.size.width / 2; x += frame.size.width + gap }
        } else if self == .spreadDown {
            let column = frames.sorted { ($0.value.center.y, $0.key) < ($1.value.center.y, $1.key) }
            let first = column[0].value, last = column[column.count - 1].value
            let gap = (last.maxY - first.minY - column.reduce(0) { $0 + $1.value.size.height }) / Double(column.count - 1)
            var y = first.minY
            for (id, frame) in column { centers[id]?.y = y + frame.size.height / 2; y += frame.size.height + gap }
        }
        return centers
    }
}

extension Topic {
    /// 只保留文字: without markers, labels, notes, pictures, links and task.
    /// A formula stays: it is what the topic says.
    public mutating func keepTextOnly() {
        taskInfo = TaskInfo()
        rawFields["task"] = nil
        markers = []
        labels = []
        note = nil
        href = nil
        if equation == nil { image = nil }
    }
}
