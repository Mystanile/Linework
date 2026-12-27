import XCTest
import SwiftUI
import SwiftData
import PencilKit
@testable import Linework

/// A page's ink between "save asked for" and "bytes on disk". Saves run off
/// the main thread, so anything that reads the page meanwhile must see the
/// new ink, not the file it is about to replace.
@MainActor
final class PendingSaveTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func ink(_ count: Int) -> PKDrawing {
        PKDrawing(strokes: (0..<count).map { i in
            let y = CGFloat(i * 20 + 20)
            let points = [CGPoint(x: 20, y: y), CGPoint(x: 120, y: y)].map {
                PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: Double(i))))
        })
    }

    private func slowStore() -> DrawingStore {
        var store = DrawingStore.inDirectory(folder)
        store.write = { data, url in Thread.sleep(forTimeInterval: 0.2); try data.write(to: url) }
        return store
    }

    /// Turn the page and straight back: the canvas was filled from the file
    /// the save was still replacing, and the next stroke saved that old ink
    /// over the new.
    func testLoadDuringASave_returnsTheInkBeingSaved() async throws {
        let store = slowStore(), page = UUID()
        try store.save(ink(1), pageID: page)
        let saving = DrawingStore.saveDetached(store, ink(3), pageID: page)
        XCTAssertEqual(store.load(pageID: page)?.strokes.count, 3)
        _ = await saving.value
        XCTAssertEqual(store.load(pageID: page)?.strokes.count, 3)
    }

    /// A save that failed (disk full) is the only copy of that ink.
    func testLoadAfterAFailedSave_stillReturnsTheInk() async throws {
        var store = DrawingStore.inDirectory(folder)
        let page = UUID()
        try store.save(ink(1), pageID: page)
        store.write = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        _ = await DrawingStore.saveDetached(store, ink(3), pageID: page).value
        XCTAssertEqual(store.load(pageID: page)?.strokes.count, 3)
    }

    /// Deleting a page while its last save is in flight left an ink file
    /// behind that no page names.
    func testDeletingDuringASave_leavesNoFileBehind() async throws {
        let store = slowStore(), page = UUID()
        try store.save(ink(1), pageID: page)
        let saving = DrawingStore.saveDetached(store, ink(3), pageID: page)
        store.trashDrawing(forPageID: page)
        _ = await saving.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: page).path))
        XCTAssertNil(store.load(pageID: page))
    }

    /// Save fails, sync brings a newer record, and the trash copy fails too.
    /// Once there is space, the next save must first put the old ink away.
    func testUnsavedInkThatCouldNotBeTrashed_isTrashedBeforeTheNextSave() async throws {
        let page = UUID(), good = DrawingStore.inDirectory(folder)
        var full = good
        try good.save(ink(1), pageID: page)
        full.write = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        _ = await DrawingStore.saveDetached(full, ink(3), pageID: page).value
        try DrawingStore.inDirectory(folder).save(ink(2), pageID: page)
        XCTAssertEqual(full.load(pageID: page)?.strokes.count, 2, "the synced record shows")

        _ = await DrawingStore.saveDetached(good, ink(4), pageID: page).value
        let trash = try FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("trash"), includingPropertiesForKeys: nil)
        let kept = try XCTUnwrap(trash.first { $0.lastPathComponent.contains("-unsaved") })
        XCTAssertEqual(try StrokeCodec.decode(Data(contentsOf: kept)).drawing.strokes.count, 3)
        XCTAssertEqual(good.load(pageID: page)?.strokes.count, 4)
    }
}
