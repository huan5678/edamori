import MindBridgeCore
import SwiftUI

/// 範本: pick a ready-made map; it opens as a new document.
struct TemplatePickerView: View {
    let onPick: (Workbook) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category = "全部"
    @State private var picked = MapTemplate.all[0].id
    @State private var own = OwnTemplates().all()
    @State private var renamed: OwnTemplate?
    @State private var newName = ""
    @State private var deleted: OwnTemplate?
    @State private var error: String?

    private static let ownCategory = "我的範本"
    private var shownOwn: [OwnTemplate] { ["全部", Self.ownCategory].contains(category) ? own : [] }

    private var shown: [MapTemplate] {
        category == "全部" ? MapTemplate.all : MapTemplate.all.filter { $0.category == category }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("範本").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            HStack(spacing: 0) {
                List(selection: Binding(get: { category }, set: { category = $0 ?? "全部" })) {
                    ForEach(["全部", Self.ownCategory] + MapTemplate.categories, id: \.self) { Text($0).tag($0) }
                }
                .listStyle(.sidebar)
                .frame(width: 130)
                Divider()
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3),
                              spacing: 16) {
                        ForEach(shownOwn) { ownCard($0) }
                        ForEach(shown) { template in
                            card(template.id, template.name) { TemplatePreview(template: template) }
                        }
                    }
                    .padding(16)
                }
                .overlay {
                    if category == Self.ownCategory, own.isEmpty {
                        ContentUnavailableView("還沒有自己的範本", systemImage: "square.grid.2x2",
                                               description: Text("開啟一份心智圖，再選「檔案 › 儲存為範本…」。"))
                    }
                }
            }
            Divider()
            HStack {
                if let error { Text(error).foregroundStyle(.red).lineLimit(2) }
                else { Text("範本會開成一份新的心智圖。").foregroundStyle(.secondary) }
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("建立", action: create).keyboardShortcut(.defaultAction)
                    .disabled(category == Self.ownCategory && own.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 780, height: 540)
        .onChange(of: category) { picked = shownOwn.first?.id ?? shown.first?.id ?? picked }
        .alert("重新命名範本", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }),
               presenting: renamed) { template in
            TextField("名稱", text: $newName)
            Button("取消", role: .cancel) {}
            Button("重新命名") {
                guard !OwnTemplates.fileName(newName).isEmpty else { return }
                change { try $0.rename(template, to: newName) }
            }
        }
        .confirmationDialog("要刪除範本「\(deleted?.name ?? "")」嗎？", isPresented: Binding(
            get: { deleted != nil }, set: { if !$0 { deleted = nil } }), presenting: deleted) { template in
            Button("刪除", role: .destructive) { change { try $0.delete(template) } }
        } message: { _ in Text("用它建立的心智圖不受影響。這個動作無法復原。") }
    }

    private func change(_ change: (OwnTemplates) throws -> Void) {
        do { try change(OwnTemplates()); error = nil } catch { self.error = error.localizedDescription }
        own = OwnTemplates().all()
        if picked.hasPrefix("own:"), !own.contains(where: { $0.id == picked }) {
            picked = shownOwn.first?.id ?? MapTemplate.all[0].id
        }
    }

    private func ownCard(_ template: OwnTemplate) -> some View {
        card(template.id, template.name) { OwnTemplatePreview(template: template) }
            .contextMenu {
                Button("重新命名…") { newName = template.name; renamed = template }
                Button("刪除…", role: .destructive) { deleted = template }
            }
            .accessibilityAction(named: "重新命名") { newName = template.name; renamed = template }
            .accessibilityAction(named: "刪除") { deleted = template }
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("重新命名…") { newName = template.name; renamed = template }
                    Button("刪除…", role: .destructive) { deleted = template }
                } label: { Image(systemName: "ellipsis.circle.fill") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .fixedSize().padding(6)
                    .accessibilityLabel("「\(template.name)」的選項")
            }
    }

    private func card(_ id: String, _ name: String, @ViewBuilder preview: () -> some View) -> some View {
        let isPicked = picked == id
        return VStack(spacing: 6) {
            preview()
                .frame(height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isPicked ? Color.accentColor : Color.primary.opacity(0.14),
                                  lineWidth: isPicked ? 2.5 : 1))
            Text(name).fontWeight(isPicked ? .semibold : .regular).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if picked == id, NSApp.currentEvent?.clickCount == 2 { create() }
            picked = id
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { picked = id }
    }

    private func create() {
        if let template = own.first(where: { $0.id == picked }) {
            do {
                let workbook = try template.makeWorkbook()
                dismiss()
                onPick(workbook)
            } catch { self.error = "無法開啟範本：\(error.localizedDescription)" }
            return
        }
        guard let template = MapTemplate.all.first(where: { $0.id == picked }) else { return }
        dismiss()
        onPick(template.makeWorkbook())
    }
}

/// The picture saved with the template.
private struct OwnTemplatePreview: View {
    let template: OwnTemplate
    @State private var picture: NSImage?

    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
            if let picture { Image(nsImage: picture).resizable().scaledToFit() }
            else { Image(systemName: "doc").font(.largeTitle).foregroundStyle(.tertiary) }
        }
        .task(id: template.url) {
            let url = template.url
            let data = await Task.detached {
                (try? Data(contentsOf: url)).flatMap { XMindPackage.thumbnailData(fromPackageData: $0) }
            }.value
            picture = data.flatMap(NSImage.init(data:))
        }
    }
}

/// The template drawn as it will open.
private struct TemplatePreview: View {
    let sheet: Sheet
    let picture: MapSnapshotView

    @MainActor private static var cache: [String: Sheet] = [:]

    init(template: MapTemplate) {
        let sheet = Self.cache[template.id] ?? template.makeSheet()
        Self.cache[template.id] = sheet
        self.sheet = sheet
        picture = MapSnapshotView(sheet: sheet, entries: [:], margin: 24)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / picture.size.width,
                            geometry.size.height / picture.size.height)
            picture.scaleEffect(scale)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .background(MapSnapshotView.themeBackground(sheet))
    }
}
