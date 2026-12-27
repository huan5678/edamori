import XCTest
@testable import MindBridgeCore

/// Emphasis, lining up, text only, and merging files.
final class EditingFeatureTests: XCTestCase {
    private func sheet() -> Sheet {
        var root = Topic(id: "r", title: "根", children: [
            Topic(id: "a", title: "甲", children: [Topic(id: "a1", title: "一"), Topic(id: "a2", title: "二")]),
            Topic(id: "b", title: "乙", children: [Topic(id: "b1", title: "三")])])
        root.detachedChildren = [Topic(id: "f", title: "自由")]
        return Themes.edamori.applied(to: Sheet(id: "s", title: "圖", rootTopic: root))
    }

    func testEmphasisIsStoredLikeXmindAndSurvivesAnotherTheme() throws {
        var sheet = sheet()
        sheet.setEmphasis(.veryImportant, of: ["a", "a1"])
        sheet.setEmphasis(.important, of: ["b"])
        sheet.setEmphasis(.crossedOut, of: ["b1"])
        let read = try XMindParser().parse(data: XMindWriter().write(Workbook(sheets: [sheet]))).sheets[0]
        XCTAssertEqual(read.rootTopic.find(id: "a")?.rawFields["class"], .string("importantTopic"))
        XCTAssertEqual(read.rootTopic.find(id: "b")?.emphasis, .important)
        XCTAssertEqual(read.theme?["importantTopic"]?["properties"]?["svg:fill"]?.stringValue, "#C8372D")
        for shown in [read, Themes.ocean.applied(to: read), Sheet(rootTopic: read.rootTopic)] {
            let styles = SheetStyles(sheet: shown)
            XCTAssertEqual(styles["a"].fill, "#C8372D")
            XCTAssertEqual(styles["a1"].fill, "#C8372D")
            XCTAssertEqual(styles["b"].fill, "#F2C14E")
            XCTAssertTrue(styles["b1"].isStruckThrough)
            XCTAssertFalse(styles["a2"].isStruckThrough)
        }
        // What the user's theme says about it is left alone.
        var own = self.sheet()
        own.setTheme("importantTopic", ["svg:fill": "#112233"])
        own.setEmphasis(.veryImportant, of: ["a"])
        XCTAssertEqual(SheetStyles(sheet: own)["a"].fill, "#112233")
        sheet.setEmphasis(nil, of: ["a"])
        XCTAssertNil(sheet.rootTopic.find(id: "a")?.rawFields["class"])
    }

    func testSameKind() {
        var sheet = sheet()
        XCTAssertEqual(sheet.topicIds(sameKindAs: "a"), ["a", "b"])
        XCTAssertEqual(sheet.topicIds(sameKindAs: "a1"), ["a1", "a2", "b1"])
        XCTAssertEqual(sheet.topicIds(sameKindAs: "f"), ["f"])
        sheet.setEmphasis(.important, of: ["a", "b1"])
        XCTAssertEqual(sheet.topicIds(sameKindAs: "a"), ["a", "b1"])
        XCTAssertEqual(sheet.topicIds(sameKindAs: "b"), ["b"])
    }

    func testArrange() {
        func frame(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> LayoutRect {
            LayoutRect(origin: LayoutPoint(x: x, y: y), size: LayoutSize(width: width, height: height))
        }
        let frames = ["a": frame(0, 0, 100, 40), "b": frame(130, 90, 60, 20), "c": frame(300, 50, 40, 60)]
        XCTAssertEqual(TopicArrangement.left.centers(of: frames).mapValues(\.x), ["a": 50, "b": 30, "c": 20])
        XCTAssertEqual(TopicArrangement.right.centers(of: frames).mapValues(\.x), ["a": 290, "b": 310, "c": 320])
        XCTAssertEqual(TopicArrangement.center.centers(of: frames).mapValues(\.x), ["a": 170, "b": 170, "c": 170])
        XCTAssertEqual(TopicArrangement.top.centers(of: frames).mapValues(\.y), ["a": 20, "b": 10, "c": 30])
        XCTAssertEqual(TopicArrangement.bottom.centers(of: frames).mapValues(\.y), ["a": 90, "b": 100, "c": 80])
        // 340 across, 200 of it topics: two gaps of 70.
        XCTAssertEqual(TopicArrangement.spreadAcross.centers(of: frames).mapValues(\.x), ["a": 50, "b": 200, "c": 320])
        XCTAssertEqual(TopicArrangement.spreadAcross.centers(of: frames).mapValues(\.y), frames.mapValues(\.center.y))
        let two = frames.filter { $0.key != "c" }
        XCTAssertEqual(TopicArrangement.spreadDown.centers(of: two), two.mapValues(\.center))
    }

    func testKeepTextOnly() {
        var topic = Topic(id: "t", title: "文字", children: [Topic(id: "c", title: "子")], labels: [Label(title: "標")],
                          markers: [Marker(markerId: "flag-red")], note: Note(raw: ["plain": .object(["content": .string("備註")])]), href: "https://example.com",
                          image: TopicImage(entryName: "resources/a.png", width: 10, height: 10))
        topic.taskInfo.progress = 50
        topic.taskInfo.priority = 1
        topic.keepTextOnly()
        XCTAssertEqual(topic, Topic(id: "t", title: "文字", children: [Topic(id: "c", title: "子")]))
    }

    func testMergeKeepsPicturesApartAndLinksWorking() throws {
        func workbook(_ picture: Data, sheets: Int) -> Workbook {
            var first = sheet()
            first.rootTopic.children[0].image = TopicImage(entryName: "resources/a.png", width: 10, height: 10)
            first.rootTopic.children[1].href = "xap:resources/same.pdf"
            first.watermark = Watermark(imageSource: "xap:resources/a.png", width: 10, height: 10)
            var result = Workbook(sheets: [first])
            if sheets > 1 {
                result.sheets.append(Sheet(id: "s2", title: "第二", rootTopic: Topic(id: "r2", title: "二", href: "xmind:#a")))
            }
            result.extraEntries = ["resources/a.png": picture, "resources/same.pdf": Data([7]), "Thumbnails/thumbnail.png": picture]
            return result
        }
        var mine = workbook(Data([1]), sheets: 1)
        let before = mine
        try mine.append(workbook(Data([2]), sheets: 2), named: "其他")
        XCTAssertEqual(mine.sheets[0], before.sheets[0])
        XCTAssertEqual(mine.sheets.map(\.title), ["圖", "其他・圖", "其他・第二"])
        XCTAssertEqual(mine.extraEntries["resources/a.png"], Data([1]))
        XCTAssertEqual(mine.extraEntries["Thumbnails/thumbnail.png"], Data([1]))
        let added = mine.sheets[1], entry = try XCTUnwrap(added.rootTopic.children[0].image.flatMap { TopicImage.entryName(for: $0.src) })
        XCTAssertNotEqual(entry, "resources/a.png")
        XCTAssertTrue(entry.hasSuffix(".png"))
        XCTAssertEqual(mine.extraEntries[entry], Data([2]))
        XCTAssertEqual(added.watermark?.source, "xap:" + entry)
        XCTAssertEqual(added.rootTopic.children[1].href, "xap:resources/same.pdf")
        XCTAssertEqual(mine.extraEntries.count, 4)
        // The link between its sheets goes to the copy, not to mine.
        XCTAssertEqual(mine.sheets[2].rootTopic.topicLink?.targetTopicId, added.rootTopic.children[0].id)
        XCTAssertNotEqual(added.rootTopic.children[0].id, "a")
        XCTAssertEqual(Set(mine.sheets.map(\.id)).count, 3)
        let read = try XMindParser().parse(data: XMindWriter().write(mine))
        XCTAssertEqual(read.sheets.count, 3)
        XCTAssertEqual(read.sheets[2].rootTopic.topicLink?.targetTopicId, read.sheets[1].rootTopic.children[0].id)
    }
}
