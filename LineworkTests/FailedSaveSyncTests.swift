import XCTest
import PencilKit
@testable import Linework

@MainActor
final class FailedSaveSyncTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FailedSaveSyncTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func ink(_ count: Int) -> PKDrawing {
        PKDrawing(strokes: (0..<count).map { i in
            let y = CGFloat(i * 20 + 20)
            let points = [CGPoint(x: 20, y: y), CGPoint(x: 120, y: y)].map {
                PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black),
                            path: PKStrokePath(controlPoints: points,
                                               creationDate: Date(timeIntervalSince1970: Double(i))))
        })
    }

    /// A failed local save remains pending in the live store. Sync can replace
    /// the record through its own DrawingStore instance, but load must then
    /// read the accepted on-disk record instead of shadowing it with stale ink.
    func testIncomingRecordReplacement_supersedesFailedPendingSave() async throws {
        let pageID = UUID()
        var live = DrawingStore.inDirectory(directory)
        try live.save(ink(1), pageID: pageID)

        live.write = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        _ = await DrawingStore.saveDetached(live, ink(3), pageID: pageID).value
        live.write = { try $0.write(to: $1) }

        // Sync's store instance has a separate StrokeIDCache but writes the
        // same local payload path after deciding the incoming page wins.
        let sync = DrawingStore.inDirectory(directory)
        try sync.save(ink(2), pageID: pageID)

        XCTAssertEqual(live.load(pageID: pageID)?.strokes.count, 2,
                       "a stale failed save must not mask the incoming record on disk")
        let trash = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("trash").path)
        XCTAssertTrue(trash.contains { $0.hasPrefix(pageID.uuidString) }, "the unsaved ink is in the trash: \(trash)")
    }
}
