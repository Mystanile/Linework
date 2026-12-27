import XCTest
@testable import Linework

final class ElementPlacementTests: XCTestCase {
    func testElementPlacementStaysInsidePageAfterRepeatedCollisions() {
        let size = CGSize(width: 100, height: 100)
        let pageSize = CGSize(width: 612, height: 792)
        let first = CGPoint(x: 256, y: 346)
        let occupied = (0..<20).map { step in
            CGPoint(x: first.x + CGFloat(step) * 24, y: first.y + CGFloat(step) * 24)
        }
        let origin = NotebookDetailView.elementOrigin(
            centeredOn: CGPoint(x: 306, y: 396), size: size, pageSize: pageSize, taken: occupied
        )
        let pageRect = CGRect(origin: .zero, size: pageSize)
        let elementRect = CGRect(origin: origin, size: size)

        XCTAssertTrue(pageRect.contains(elementRect), "element \(elementRect) escaped page \(pageRect)")
    }
}
