import XCTest

/// Scratching ink out erases it, and one or two undos bring it back.
final class ScribbleUITests: LineworkUITestCase {
    func testUndoAfterScribbleErase_bringsTheInkBack() {
        openNewNotebook("Scribble")
        let mid = middle
        Touches.drag([CGPoint(x: mid.x - 60, y: mid.y), CGPoint(x: mid.x + 60, y: mid.y)], duration: 0.4)
        expectStrokes(1, "a line")
        var scratch: [CGPoint] = []
        for _ in 0..<6 {
            scratch += [CGPoint(x: mid.x - 60, y: mid.y - 4), CGPoint(x: mid.x + 60, y: mid.y + 4)]
        }
        Touches.drag(scratch, duration: 1.2)
        expectStrokes(0, "the scribble erased the line")
        app.buttons["Undo"].firstMatch.tap()
        expectStrokes(1, "undo brought the line back")
    }
}
