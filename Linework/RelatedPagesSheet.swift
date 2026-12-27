import SwiftUI
import SwiftData

/// The pages closest in meaning to the open one. A tap opens the page.
struct RelatedPagesSheet: View {
    let pageID: UUID
    let notebookID: UUID
    let onSelect: (UUID) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    /// nil while the scoring runs.
    @State private var pages: [Page]?

    var body: some View {
        NavigationStack {
            Group {
                if let pages, !pages.isEmpty {
                    List(pages, id: \.id) { page in
                        Button(LinkedFromStrip.label(for: page, currentNotebookID: notebookID)) {
                            dismiss()
                            onSelect(page.id)
                        }
                    }
                } else if pages != nil {
                    ContentUnavailableView("No Related Pages", systemImage: "square.stack.3d.up",
                                           description: Text("Linework compares the words on your pages. Open search once so it can read new handwriting."))
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Related Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: pageID) {
            let hits = await SemanticSearch.similarDetached(to: pageID, limit: 12, excluding: [pageID]).value
            guard !Task.isCancelled else { return }
            pages = Array(SemanticResolver.pages(for: hits, in: modelContext).prefix(8))
        }
    }
}
