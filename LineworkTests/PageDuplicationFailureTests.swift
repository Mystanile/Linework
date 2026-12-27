import XCTest
import SwiftData
import PencilKit
@testable import Linework

@MainActor
final class PageDuplicationFailureTests: XCTestCase {
    private static let schema = Schema([
        Folder.self, Notebook.self, Page.self, TypedTextBlock.self,
        ImportedDocument.self, Link.self, Sticker.self
    ])

    func testDuplicate_doesNotReturnAnInklessCopyWhenInkCopyFails() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PageDuplicationFailureTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        var store = DrawingStore.inDirectory(directory)
        let point = PKStrokePoint(location: CGPoint(x: 10, y: 10), timeOffset: 0,
                                  size: CGSize(width: 4, height: 4), opacity: 1, force: 1,
                                  azimuth: 0, altitude: .pi / 2)
        let stroke = PKStroke(ink: PKInk(.pen, color: .black),
                              path: PKStrokePath(controlPoints: [point, point], creationDate: Date()))
        let originalInk = PKDrawing(strokes: [stroke])

        let container = try ModelContainer(for: Self.schema,
                                           configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        let notebook = Notebook(title: "N")
        context.insert(notebook)
        let source = Page(index: 0, notebook: notebook)
        context.insert(source)
        notebook.pages = [source]
        try store.save(originalInk, pageID: source.id)

        store.write = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        let copy = await PageDuplication.duplicate(source, in: notebook, documents: [],
                                                   context: context, store: store)

        XCTAssertNil(copy, "a failed ink copy must not be returned as a successful blank duplicate")
        XCTAssertEqual(notebook.pages?.count, 1)
    }
}
