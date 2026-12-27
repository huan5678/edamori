/// 很重要、重要、劃掉: marks on a topic whose look the theme decides, stored
/// as the topic's class like Xmind does.
public enum TopicEmphasis: String, CaseIterable, Sendable {
    case veryImportant = "importantTopic", important = "minorTopic", crossedOut = "expiredTopic"

    /// For themes that have no look of their own for it.
    var look: [String: String] {
        func filled(_ fill: String, _ text: String) -> [String: String] {
            ["svg:fill": fill, "fill-pattern": "solid", "fo:color": text, "fo:font-weight": "700", "border-line-width": "0pt"]
        }
        switch self {
        case .veryImportant: return filled("#C8372D", "#FFFFFF")
        case .important: return filled("#F2C14E", "#2B2D2F")
        case .crossedOut: return ["fo:text-decoration": "line-through"]
        }
    }
}

extension Topic {
    public var emphasis: TopicEmphasis? {
        get { rawFields["class"]?.stringValue.flatMap(TopicEmphasis.init(rawValue:)) }
        set { rawFields["class"] = newValue.map { .string($0.rawValue) } }
    }
}

extension Sheet {
    /// The theme gets the look as well if it has none, so that Xmind shows
    /// the same.
    public mutating func setEmphasis(_ emphasis: TopicEmphasis?, of ids: [String]) {
        for id in ids { rootTopic.update(id: id) { $0.emphasis = emphasis } }
        if let emphasis, theme?[emphasis.rawValue]?["properties"]?.objectValue?.isEmpty != false {
            setTheme(emphasis.rawValue, emphasis.look)
        }
    }

    /// Topics Xmind would call the same type: marked the same way, or else
    /// the same kind of topic.
    public func topicIds(sameKindAs id: String) -> [String] {
        var kinds: [(id: String, kind: String)] = []
        func visit(_ topic: Topic, _ kind: String, below: String) {
            kinds.append((topic.id, topic.emphasis?.rawValue ?? kind))
            topic.children.forEach { visit($0, below, below: "subTopic") }
            topic.detachedChildren.forEach { visit($0, "floatingTopic", below: "subTopic") }
            topic.summaryTopics.forEach { visit($0, "summaryTopic", below: "subTopic") }
            topic.callouts.forEach { visit($0, "calloutTopic", below: "subTopic") }
        }
        visit(rootTopic, "centralTopic", below: "mainTopic")
        guard let kind = kinds.first(where: { $0.id == id })?.kind else { return [] }
        return kinds.filter { $0.kind == kind }.map(\.id)
    }
}
