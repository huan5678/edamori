import AppKit
import MindBridgeCore
import UniformTypeIdentifiers

/// 匯入: other mind-map, outline and text formats, opened as a new document.
@MainActor
enum ImportHelper {
    static let extensions = ["md", "markdown", "opml", "mm", "mmap", "docx", "txt"]

    static func importAsNewDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "可匯入 Markdown、OPML、FreeMind、MindManager、Word 與純文字檔"
        panel.prompt = "匯入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var workbook = try read(url)
            // Files that bring no look of their own get the preferred one.
            workbook.sheets = workbook.sheets.map { $0.hasTheme ? $0 : Prefs.styled($0) }
            openNewDocument(workbook)
        } catch {
            let alert = NSAlert()
            alert.messageText = "無法匯入「\(url.lastPathComponent)」"
            alert.informativeText = "檔案可能已損毀，或內容不是支援的格式。\n\(error.localizedDescription)"
            alert.runModal()
        }
    }

    /// 合併: the sheets of other files, after those of this one.
    static func merge(into state: DocumentState) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xmindWorkbook] + extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.message = "選擇要合併的檔案，每張圖面會加到目前檔案的後面"
        panel.prompt = "合併"
        guard panel.runModal() == .OK else { return }
        let skipped = merge(panel.urls, into: state)
        guard !skipped.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "有 \(skipped.count) 個檔案沒有合併"
        alert.informativeText = skipped.joined(separator: "\n")
        alert.runModal()
    }

    /// Returns what was left out, and why.
    static func merge(_ urls: [URL], into state: DocumentState) -> [String] {
        var merged = state.workbook, skipped: [String] = []
        let first = merged.sheets.count
        for url in urls {
            do {
                var other = try read(url)
                other.sheets = other.sheets.map { $0.hasTheme ? $0 : Prefs.styled($0) }
                if other.sheets.contains(where: { $0.rootTopic.isDeeper(than: Topic.maxDepth) }) {
                    skipped.append("\(url.lastPathComponent)：超過 \(Topic.maxDepth) 層")
                    continue
                }
                try merged.append(other, named: url.deletingPathExtension().lastPathComponent)
            } catch XMindParseError.encrypted {
                skipped.append("\(url.lastPathComponent)：有密碼保護，請先開啟並移除密碼")
            } catch {
                skipped.append("\(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        if merged.sheets.count > first {
            state.mutate("合併檔案") { $0 = merged }
            state.switchSheet(index: first)
        }
        return skipped
    }

    static func read(_ url: URL) throws -> Workbook {
        let data = try Data(contentsOf: url)
        switch url.pathExtension.lowercased() {
        case "xmind": return try XMindParser().parse(data: data)
        case "docx": return try Importer.docx(data)
        case "mmap": return try Importer.mindManager(data)
        default: break
        }
        // UTF-8, UTF-16 with a mark, or whatever the system recognises.
        var converted: NSString?
        NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &converted,
                                usedLossyConversion: nil)
        guard let text = String(data: data, encoding: .utf8) ?? (converted as String?) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        let title = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "opml": return try Importer.opml(text)
        case "mm": return try Importer.freeMind(text)
        case "txt": return try Importer.plainText(text, title: title)
        default: return Workbook(sheets: [Importer.markdown(text)])
        }
    }
}
