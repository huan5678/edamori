import Foundation

extension Workbook {
    /// Adds the sheets of another file at the end. Its ids are renewed, and
    /// a file of it that has the name of a different one here gets a new
    /// name, or its topics would show the wrong picture.
    public mutating func append(_ other: Workbook, named name: String) throws {
        var renamed: [String: String] = [:]
        for (entry, data) in other.extraEntries.sorted(by: { $0.key < $1.key }) where entry.hasPrefix("resources/") {
            if let mine = extraEntries[entry], mine != data {
                let kind = (entry as NSString).pathExtension
                let new = "resources/" + Topic.makeId() + (kind.isEmpty ? "" : "." + kind)
                renamed[entry] = new
                extraEntries[new] = data
            } else {
                extraEntries[entry] = data
            }
        }
        // One map for all sheets: links lead from one to another.
        var ids: [String: String] = [:]
        for sheet in other.sheets { sheet.rootTopic.walk { ids[$0.id] = Topic.makeId() } }
        for sheet in other.sheets {
            var sheet = sheet
            if !renamed.isEmpty {
                let json = XMindWriter().sheetJSON(sheet).replacingResources(renamed)
                sheet = try XMindJSONParser.parseSheet(json)
                sheet.rootTopic.readImageSizes(from: extraEntries)
            }
            sheet = sheet.replacingIds(ids)
            sheet.title = other.sheets.count == 1 || sheet.title.isEmpty ? name : name + "・" + sheet.title
            sheets.append(sheet)
        }
    }
}

private extension JSONValue {
    /// "xap:resources/…" wherever it is: pictures, attachments, notes,
    /// watermark, markers.
    func replacingResources(_ names: [String: String]) -> JSONValue {
        switch self {
        case .string(let text):
            guard text.contains("xap:resources/") else { return self }
            var result = "", rest = text[...]
            while let start = rest.range(of: "xap:resources/") {
                result += rest[..<start.lowerBound]
                // Up to the end of an attribute, or all of it.
                let end = rest[start.upperBound...].firstIndex { "\"'<>".contains($0) } ?? rest.endIndex
                let entry = String(rest[start.lowerBound..<end].dropFirst(4))
                result += "xap:" + (names[entry] ?? entry)
                rest = rest[end...]
            }
            return .string(result + rest)
        case .array(let items): return .array(items.map { $0.replacingResources(names) })
        case .object(let fields): return .object(fields.mapValues { $0.replacingResources(names) })
        default: return self
        }
    }
}
