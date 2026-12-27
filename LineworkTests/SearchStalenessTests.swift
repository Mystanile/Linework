import XCTest
import SwiftData
@testable import Linework

@MainActor
final class SearchStalenessTests: XCTestCase {
    private let schema = Schema([
        Folder.self, Notebook.self, Page.self, TypedTextBlock.self,
        ImportedDocument.self, Link.self, Sticker.self, Recording.self
    ])

    func testSameLengthTranscriptEditInvalidatesCachedSearchText() throws {
        SearchIndex.resetBlobCache()
        defer { SearchIndex.resetBlobCache() }
        let container = try ModelContainer(for: schema,
                                           configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        let page = Page(index: 0)
        let recording = Recording(page: page, startedAt: Date(), duration: 4, fileRef: "a.m4a")
        recording.transcript = "cat"
        page.recordings = [recording]
        context.insert(page)
        context.insert(recording)

        XCTAssertTrue(SearchIndex.cachedSearchableText(for: page, importedDocuments: []).contains("cat"))
        recording.transcript = "dog" // Same Character count; no page clock moves.
        let refreshed = SearchIndex.cachedSearchableText(for: page, importedDocuments: [])

        XCTAssertFalse(refreshed.contains("cat"), "the previous transcript must not remain searchable")
        XCTAssertTrue(refreshed.contains("dog"), "the replacement transcript must be searchable")
    }
}

final class SemanticStalenessTests: XCTestCase {
    private final class StubEmbedder: SemanticEmbedder, @unchecked Sendable {
        var isAvailable: Bool { true }
        func embed(_ text: String) -> [Float]? {
            switch text.lowercased() {
            case "cat": return [1, 0]
            case "dog": return [0, 1]
            default: return nil
            }
        }
    }

    func testTextThatNoLongerEmbedsDoesNotKeepThePreviousPageVector() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SemanticStaleEntryHunt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = SemanticIndex(directory: directory, embedder: StubEmbedder())
        let pageID = UUID()

        XCTAssertTrue(index.index(pageID: pageID, text: "cat"))
        XCTAssertEqual(index.search(query: "cat", limit: 10).map(\.pageID), [pageID])
        XCTAssertFalse(index.index(pageID: pageID, text: ""))

        XCTAssertTrue(index.search(query: "cat", limit: 10).isEmpty,
                      "old vectors must not keep matching after the page's current text has no vector")
    }
}
