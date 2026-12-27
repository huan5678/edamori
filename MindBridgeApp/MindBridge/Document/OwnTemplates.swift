import AppKit
import MindBridgeCore
import SwiftUI

/// A template of the user's own: a whole .xmind file, named after itself.
struct OwnTemplate: Identifiable {
    let url: URL
    var id: String { "own:" + url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }

    func makeWorkbook() throws -> Workbook {
        var workbook = try XMindParser().parse(data: Data(contentsOf: url))
        workbook.sourceFormat = .newDocument
        return workbook
    }
}

/// Where they are kept: a folder in the app's own Application Support.
struct OwnTemplates {
    var folder = URL.applicationSupportDirectory
        .appending(path: Bundle.main.bundleIdentifier ?? "Edamori").appending(path: "Templates")

    func all() -> [OwnTemplate] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "xmind" }.map(OwnTemplate.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The name as a file can have it; empty when nothing is left of it.
    static func fileName(_ name: String) -> String {
        let clean = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.newlines).union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: .whitespaces)
        // A leading dot hides the file; 255 bytes is the longest name.
        var short = String(clean.drop { $0 == "." })
        while short.utf8.count > 200 { short.removeLast() }
        return short
    }

    private func url(_ name: String) -> URL { folder.appending(path: Self.fileName(name) + ".xmind") }

    func contains(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

    /// Replaces one of the same name. Never encrypted: a template opens
    /// without asking for anything.
    func save(_ workbook: Workbook, as name: String, thumbnail: Data?) throws {
        var workbook = workbook
        workbook.protection = nil
        workbook.extraEntries["Thumbnails/thumbnail.png"] = thumbnail
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XMindWriter().write(workbook).write(to: url(name), options: .atomic)
    }

    /// Fails when the name is taken.
    func rename(_ template: OwnTemplate, to name: String) throws {
        let target = url(name)
        guard target != template.url else { return }
        try FileManager.default.moveItem(at: template.url, to: target)
    }

    func delete(_ template: OwnTemplate) throws { try FileManager.default.removeItem(at: template.url) }
}

/// 儲存為範本: asks for the name.
struct SaveTemplateView: View {
    @ObservedObject var state: DocumentState
    @Binding var isPresented: Bool
    @State private var name = ""
    @State private var error: String?
    @FocusState private var isFocused: Bool
    private let templates = OwnTemplates()

    private var isTaken: Bool { templates.contains(name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("儲存為範本").font(.headline)
                Text("整份檔案的圖面、樣式、圖片和附件都會存起來，之後可以從「我的範本」開新檔。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            TextField("名稱", text: $name).textFieldStyle(.roundedBorder).focused($isFocused)
            if state.workbook.protection != nil {
                SwiftUI.Label("這份檔案有密碼，但範本不會加密。", systemImage: "lock.open").foregroundStyle(.orange)
            }
            if isTaken { Text("已經有同名的範本，儲存後會取代它。").font(.caption).foregroundStyle(.secondary) }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button(isTaken ? "取代" : "儲存", action: save).keyboardShortcut(.defaultAction)
                    .disabled(OwnTemplates.fileName(name).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            name = OwnTemplates.fileName(String(state.workbook.sheets[0].rootTopic.title.prefix(60)))
            isFocused = true
        }
    }

    private func save() {
        let first = state.workbook.sheets[0], entries = state.workbook.extraEntries
        let layout = LayoutEngine().layout(sheet: first, measurer: CoreTextMeasurer(sheet: first))
        do {
            try templates.save(state.workbookForSaving, as: name,
                               thumbnail: ThumbnailRenderer.render(sheet: first, layout: layout, entries: entries))
            isPresented = false
        } catch {
            self.error = "無法儲存範本：\(error.localizedDescription)"
        }
    }
}
