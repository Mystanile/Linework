import Foundation
import CoreGraphics
import SwiftData
@testable import Linework

/// The app no longer makes nodes or transclusions, but old libraries hold
/// them and they must keep syncing. The tests make them here.
extension Links {
    @discardableResult
    static func makeNode(on page: Page, strokeIDs: [String], title: String, anchor: CGRect,
                         in context: ModelContext, now: Date = Date(), id: UUID? = nil) -> Link {
        insert(kind: "node", from: page, to: page.id, frame: anchor, in: context, now: now, id: id) {
            $0.strokeIDs = strokeIDs
            $0.title = title
        }
    }

    @discardableResult
    static func addTransclusion(of node: Link, onto host: Page, frame: CGRect,
                                in context: ModelContext, now: Date = Date()) -> Link {
        insert(kind: "transclusion", from: host, to: node.sourcePageID, frame: frame, in: context, now: now, id: nil) {
            $0.destinationID = node.id.uuidString
        }
    }

    private static func insert(kind: String, from page: Page, to destination: UUID, frame: CGRect,
                               in context: ModelContext, now: Date, id: UUID?, fill: (Link) -> Void) -> Link {
        let link = Link(sourcePageID: page.id, destinationPageID: destination)
        if let id { link.id = id }
        link.kind = kind
        link.destinationKind = "region"
        link.anchorX = Double(frame.minX)
        link.anchorY = Double(frame.minY)
        link.anchorWidth = Double(frame.width)
        link.anchorHeight = Double(frame.height)
        fill(link)
        context.insert(link)
        page.markModified(at: now)
        try? context.save()
        return link
    }
}
