import Foundation
import CoreGraphics
import SwiftData

/// The one place that changes a `Link`. A link syncs with its source page,
/// and `contentSignature` hashes only page `modifiedAt`, so every change
/// here marks the source page(s) modified (M2 task 1).
enum Links {
    /// A picked destination. Saves, so the caller need not.
    static func setDestination(_ link: Link, toPage pageID: UUID, in context: ModelContext, now: Date = Date()) {
        link.destinationPageID = pageID
        markSources([link.sourcePageID], in: context, now: now)
        try? context.save()
    }

    // MARK: Tape (recall)

    /// What undoing a tape's removal (or redoing its making) needs.
    struct TapeSnapshot: Equatable {
        var id: UUID
        var pageID: UUID
        var strokeIDs: [String]
        var anchor: CGRect
        var reviewState: String?
    }

    static func isTape(_ link: Link) -> Bool { link.kind == "tape" }

    /// A strip of tape over `strokeIDs` on `page`: a self-link of kind
    /// "tape", no title, the anchor being the region's bounds when made.
    /// The ink is untouched. Marks the page and saves. `id` and
    /// `reviewState` restore a removed tape under its old identity and
    /// schedule.
    @discardableResult
    static func makeTape(on page: Page, strokeIDs: [String], anchor: CGRect,
                         in context: ModelContext, now: Date = Date(),
                         id: UUID? = nil, reviewState: String? = nil) -> Link {
        let link = Link(sourcePageID: page.id, destinationPageID: page.id)
        // Before the insert, because an id changed after insert is a second identity.
        if let id { link.id = id }
        link.kind = "tape"
        link.destinationKind = "region"
        link.strokeIDs = strokeIDs
        link.title = nil
        link.reviewState = reviewState
        setFrame(link, anchor)
        context.insert(link)
        page.markModified(at: now)
        try? context.save()
        return link
    }

    /// Takes a tape off its page and returns what `makeTape` needs to put it
    /// back. Marks the page and saves. The ink is untouched.
    @discardableResult
    static func removeTape(_ link: Link, in context: ModelContext, now: Date = Date()) -> TapeSnapshot {
        let snapshot = tapeSnapshot(of: link)
        let host = link.sourcePageID
        context.delete(link)
        markSources([host], in: context, now: now)
        try? context.save()
        return snapshot
    }

    static func tapeSnapshot(of link: Link) -> TapeSnapshot {
        TapeSnapshot(id: link.id, pageID: link.sourcePageID, strokeIDs: link.strokeIDs ?? [],
                     anchor: CGRect(x: link.anchorX, y: link.anchorY, width: link.anchorWidth, height: link.anchorHeight),
                     reviewState: link.reviewState)
    }

    /// The single writer of `Link.reviewState`. Marks the source page (a link
    /// syncs with its page, and `contentSignature` hashes only the page's
    /// date) and saves.
    static func setReviewState(_ link: Link, _ state: ReviewScheduler.State, in context: ModelContext,
                               now: Date = Date()) {
        link.reviewState = ReviewScheduler.encode(state)
        markSources([link.sourcePageID], in: context, now: now)
        try? context.save()
    }

    /// The tapes of `links` that are due at `now` (never reviewed counts as
    /// due), restricted to `pageIDs` and minus `excluding` (tapes whose ink
    /// is gone). Never-reviewed first, then by due date; ties by page then
    /// position, then id, so the order is stable.
    static func dueTapes(in links: [Link], pageIDs: Set<UUID>, now: Date,
                         excluding: Set<UUID> = []) -> [Link] {
        func due(_ link: Link) -> Date? { ReviewScheduler.decode(link.reviewState)?.due }
        return links
            .filter { isTape($0) && pageIDs.contains($0.sourcePageID) && !excluding.contains($0.id)
                && ReviewScheduler.isDue(ReviewScheduler.decode($0.reviewState), now: now) }
            .sorted { a, b in
                let da = due(a) ?? .distantPast, db = due(b) ?? .distantPast
                if da != db { return da < db }
                if a.sourcePageID != b.sourcePageID { return a.sourcePageID.uuidString < b.sourcePageID.uuidString }
                if a.anchorY != b.anchorY { return a.anchorY < b.anchorY }
                if a.anchorX != b.anchorX { return a.anchorX < b.anchorX }
                return a.id.uuidString < b.id.uuidString
            }
    }

    /// Due tapes per notebook, from one pass over `links`. `notebookByPage`
    /// maps a page id to its notebook id (built once by the caller).
    static func dueCounts(links: [Link], notebookByPage: [UUID: UUID], now: Date) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for link in links where isTape(link) {
            guard let notebook = notebookByPage[link.sourcePageID],
                  ReviewScheduler.isDue(ReviewScheduler.decode(link.reviewState), now: now) else { continue }
            counts[notebook, default: 0] += 1
        }
        return counts
    }

    // MARK: Transclusion

    static func isTransclusion(_ link: Link) -> Bool { link.kind == "transclusion" }

    /// The node a transclusion shows, or nil when it is gone.
    static func node(for transclusion: Link, in links: [Link]) -> Link? {
        guard isTransclusion(transclusion), let key = transclusion.destinationID else { return nil }
        return links.first { isNode($0) && $0.id.uuidString == key }
    }

    private static func setFrame(_ link: Link, _ frame: CGRect) {
        link.anchorX = Double(frame.minX)
        link.anchorY = Double(frame.minY)
        link.anchorWidth = Double(frame.width)
        link.anchorHeight = Double(frame.height)
    }

    /// After a text box's text changes: drops the box's mention links whose
    /// label is no longer between `[[ ]]` in `text`. A link with no title
    /// (made before labels were kept) goes only when the text has no
    /// `[[ ]]` at all. Marks the page and saves when something went; returns
    /// how many links went.
    @discardableResult
    static func pruneMentions(forBlock blockID: UUID, text: String, on page: Page,
                              in context: ModelContext, now: Date = Date()) -> Int {
        let key = blockID.uuidString
        let labels = PageMentions.labels(in: text)
        let hasTokens = PageMentions.hasTokens(in: text)
        let links = (try? context.fetch(FetchDescriptor<Link>())) ?? []
        var removed = 0
        for link in links where link.kind == "mention" && link.sourcePageID == page.id && link.destinationID == key {
            let keep: Bool
            if let title = link.title { keep = labels.contains(title) } else { keep = hasTokens }
            if !keep {
                context.delete(link)
                removed += 1
            }
        }
        if removed > 0 {
            page.markModified(at: now)
            try? context.save()
        }
        return removed
    }

    static func isNode(_ link: Link) -> Bool { link.kind == "node" }

    /// A link still pointing at its own page with nothing picked: what
    /// `addLink` creates before the destination picker answers. A node is
    /// also a self-link but has a kind and a destinationKind, so it is kept.
    static func isUnfinished(_ link: Link) -> Bool {
        link.kind == nil && link.destinationKind == nil && link.destinationID == nil
            && link.sourcePageID == link.destinationPageID
    }

    /// Deletes every link into or out of `pageIDs` and marks the surviving
    /// source pages outside the set. Does not save.
    static func removeAll(touching pageIDs: Set<UUID>, in context: ModelContext, now: Date = Date()) {
        guard !pageIDs.isEmpty else { return }
        let links = (try? context.fetch(FetchDescriptor<Link>())) ?? []
        var sources: Set<UUID> = []
        for link in links where pageIDs.contains(link.sourcePageID) || pageIDs.contains(link.destinationPageID) {
            if !pageIDs.contains(link.sourcePageID) { sources.insert(link.sourcePageID) }
            context.delete(link)
        }
        markSources(sources, in: context, now: now)
    }

    private static func markSources(_ ids: Set<UUID>, in context: ModelContext, now: Date) {
        guard !ids.isEmpty else { return }
        let pages = (try? context.fetch(FetchDescriptor<Page>())) ?? []
        for page in pages where ids.contains(page.id) { page.markModified(at: now) }
    }

}
