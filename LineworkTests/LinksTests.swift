import XCTest
import SwiftData
@testable import Linework

/// M2 task 5: the kind filter rule and the `Links` helpers.
@MainActor
final class LinksTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Folder.self, Notebook.self, Page.self, TypedTextBlock.self, Sticker.self, ImportedDocument.self, Link.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func makePage(_ context: ModelContext, index: Int = 0) -> Page {
        let page = Page(index: index)
        context.insert(page)
        return page
    }

    func testRemoveUnfinished_keepsANodeSelfLink() throws {
        let context = try makeContext()
        let page = makePage(context)
        let node = Links.makeNode(on: page, strokeIDs: ["A"], title: "N", anchor: .init(x: 0, y: 0, width: 10, height: 10), in: context)
        let unfinished = Link(sourcePageID: page.id, destinationPageID: page.id)
        let picked = Link(sourcePageID: page.id, destinationPageID: UUID())
        let toNode = Link(sourcePageID: page.id, destinationPageID: page.id)
        toNode.destinationKind = "region"
        toNode.destinationID = node.id.uuidString
        let mention = Link(sourcePageID: page.id, destinationPageID: page.id)
        mention.kind = "mention"

        XCTAssertFalse(Links.isUnfinished(node))
        XCTAssertTrue(Links.isUnfinished(unfinished))
        XCTAssertFalse(Links.isUnfinished(picked))
        XCTAssertFalse(Links.isUnfinished(toNode))
        XCTAssertFalse(Links.isUnfinished(mention))
    }

    func testPageElements_hasNoAnchorForANode() throws {
        let context = try makeContext()
        let page = makePage(context)
        let other = makePage(context, index: 1)
        Links.makeNode(on: page, strokeIDs: ["A"], title: "N", anchor: .init(x: 0, y: 0, width: 10, height: 10), in: context)
        let plain = Link(sourcePageID: page.id, destinationPageID: other.id)
        context.insert(plain)
        let transclusion = Link(sourcePageID: page.id, destinationPageID: other.id)
        transclusion.kind = "transclusion"
        context.insert(transclusion)
        try context.save()

        let elements = PageElements(page: page)
        XCTAssertEqual(elements.links.count, 1, "only kind == nil draws a plain anchor")
        XCTAssertEqual(elements.links.first?.destinationPageID, other.id)
    }

}
