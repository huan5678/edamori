import AppKit
import MindBridgeCore
import SwiftUI

/// What the legend of a sheet says and how big it is; sizes are Xmind's.
struct LegendContent {
    static let font = NSFont.systemFont(ofSize: 14)
    static let iconSize = 18.0, iconGap = 10.0, rowHeight = 28.0, titleHeight = 18.0
    static let separatorHeight = 21.0, padding = 10.0
    static let hint = "替主題加上標記，就會列在這裡"

    let rows: [(id: String, name: String)]
    let frame: LayoutRect
    let isOnDark: Bool

    /// nil while the sheet does not show one.
    init?(_ sheet: Sheet, map: LayoutRect) {
        guard sheet.showsLegend else { return nil }
        rows = MarkerCatalog.sorted(sheet.usedMarkerIds).map { ($0, sheet.legendName(of: $0) ?? MarkerCatalog.name($0)) }
        isOnDark = SheetStyles.isDark(sheet)
        func width(_ text: String) -> Double { ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 2 }
        let content = rows.isEmpty ? width(Self.hint)
            : Self.iconSize + Self.iconGap + min(max(rows.map { width($0.name) }.max() ?? 0, 100), 200)
        frame = LayoutRect(
            origin: sheet.legendPosition ?? Self.start(below: map),
            size: LayoutSize(width: content + Self.padding * 2,
                             height: Self.padding * 2 + Self.titleHeight + Self.separatorHeight
                                + Double(max(rows.count, 1)) * Self.rowHeight))
    }

    static func start(below map: LayoutRect) -> LayoutPoint { LayoutPoint(x: map.minX, y: map.maxY + 30) }
}

/// The legend, on the canvas and in every picture of the map.
struct LegendView: View {
    let legend: LegendContent
    var scale: CGFloat = 1

    var body: some View {
        let ink: Color = legend.isOnDark ? .white : .black
        VStack(alignment: .leading, spacing: 0) {
            text("圖例").frame(maxWidth: .infinity).frame(height: LegendContent.titleHeight * scale)
            Rectangle().fill(ink.opacity(0.2)).frame(height: max(scale, 0.5))
                .frame(height: LegendContent.separatorHeight * scale)
            if legend.rows.isEmpty {
                text(LegendContent.hint).opacity(0.55).frame(height: LegendContent.rowHeight * scale)
            }
            ForEach(legend.rows, id: \.id) { row in
                HStack(spacing: LegendContent.iconGap * scale) {
                    MarkerBadge(id: row.id, size: LegendContent.iconSize * scale).accessibilityHidden(true)
                    text(row.name)
                }
                .frame(height: LegendContent.rowHeight * scale)
            }
        }
        .foregroundStyle(ink)
        .padding(LegendContent.padding * scale)
        .frame(width: legend.frame.size.width * scale, height: legend.frame.size.height * scale)
        .background(legend.isOnDark ? Color(white: 0.12).opacity(0.85) : Color.white.opacity(0.85),
                    in: RoundedRectangle(cornerRadius: 7 * scale))
        .overlay(RoundedRectangle(cornerRadius: 7 * scale).strokeBorder(ink.opacity(0.2), lineWidth: max(scale, 0.5)))
        .accessibilityElement(children: .combine)
    }

    private func text(_ string: String) -> some View {
        Text(string).font(Font(LegendContent.font.withSize(14 * scale) as CTFont)).lineLimit(1).truncationMode(.tail)
    }
}
