import XCTest
import PencilKit
import UIKit
@testable import Linework

@MainActor
final class ScribbleEraseUndoTests: XCTestCase {
    func testUndoScribbleEraseRestoresInkWithoutTheScratchOut() throws {
        let targetPoints = (0...20).map { step in
            PKStrokePoint(location: CGPoint(x: CGFloat(step) * 4 + 10, y: 50),
                          timeOffset: Double(step) * 0.01,
                          size: CGSize(width: 4, height: 4), opacity: 1, force: 1,
                          azimuth: 0, altitude: .pi / 2)
        }
        let target = PKStroke(ink: PKInk(.pen, color: .black),
                              path: PKStrokePath(controlPoints: targetPoints, creationDate: Date(timeIntervalSinceReferenceDate: 100)))
        let scratchPoints = (0..<6).flatMap { _ in
            [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50), CGPoint(x: 10, y: 50)]
        }.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.01,
                          size: CGSize(width: 5, height: 5), opacity: 1, force: 1,
                          azimuth: 0, altitude: .pi / 2)
        }
        let scratch = PKStroke(ink: PKInk(.pen, color: .black),
                               path: PKStrokePath(controlPoints: scratchPoints, creationDate: Date(timeIntervalSinceReferenceDate: 200)))
        XCTAssertTrue(ScribbleErase.isScribble(scratch), "precondition: this follows the app's scribble-erase path")

        let drawn = PKDrawing(strokes: [target, scratch])
        let canvas = UndoableCanvas()
        canvas.drawing = drawn
        let erase = try XCTUnwrap(ScribbleErase.erase(in: drawn))
        canvas.setDrawingUndoably(erase.cleaned, undoTo: erase.before)
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
        canvas.undoManager?.undo()

        XCTAssertEqual(canvas.drawing.strokes.count, 1, "undo brings the ink back, without the scribble")
        XCTAssertNil(ScribbleErase.erase(in: canvas.drawing), "undo must not leave a scribble that erases again")
    }
}

/// A canvas outside a window has no undo manager.
private final class UndoableCanvas: PKCanvasView {
    private let manager = UndoManager()
    override var undoManager: UndoManager? { manager }
}
