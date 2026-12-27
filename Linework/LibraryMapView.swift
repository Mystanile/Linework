import SwiftUI
import SwiftData

// MARK: - Model (pure, tested)

/// The library as plain values, so the layout runs and is tested without
/// SwiftData.
nonisolated struct MapLibrary: Sendable, Equatable {
    struct FolderInfo: Sendable, Equatable { var id: UUID; var name: String; var parentID: UUID? }
    struct NotebookInfo: Sendable, Equatable {
        var id: UUID; var title: String; var folderID: UUID?; var pageCount: Int; var modifiedAt: Date
    }
    var folders: [FolderInfo] = []
    var notebooks: [NotebookInfo] = []
    /// One entry per page link that crosses from one notebook to another.
    var notebookLinks: [NotebookPair] = []

    struct NotebookPair: Sendable, Equatable { var a: UUID; var b: UUID }

    /// From the models. Smart folders and the templates notebook stay out.
    @MainActor
    static func make(folders: [Folder], notebooks: [Notebook], links: [Link]) -> MapLibrary {
        let shown = PageTemplates.libraryNotebooks(notebooks)
        var pageNotebook: [UUID: UUID] = [:]
        for notebook in shown { for page in notebook.pages ?? [] { pageNotebook[page.id] = notebook.id } }
        var pairs: [NotebookPair] = []
        for link in links where link.kind == nil || link.kind == "mention" {
            guard let a = pageNotebook[link.sourcePageID], let b = pageNotebook[link.destinationPageID], a != b else { continue }
            pairs.append(NotebookPair(a: a, b: b))
        }
        return MapLibrary(
            folders: folders.filter { $0.smartQuery == nil }
                .map { FolderInfo(id: $0.id, name: $0.name, parentID: $0.parentFolder?.id) },
            notebooks: shown.map {
                NotebookInfo(id: $0.id, title: $0.title, folderID: $0.folder?.id,
                             pageCount: $0.pages?.count ?? 0, modifiedAt: $0.modifiedAt)
            },
            notebookLinks: pairs)
    }
}

/// One level of the map, laid out: the folder you're in at the centre, its
/// notebooks around it, its subfolders as hubs on a ring with their own
/// notebooks around them. Links between notebooks are drawn between
/// whatever represents them at this level (the notebook, or the hub it is
/// filed under). Deterministic: same library, same picture.
nonisolated struct MapScene: Sendable, Equatable {
    enum Kind: Sendable, Equatable { case center, folder, notebook }

    struct Node: Sendable, Equatable, Identifiable {
        var id: UUID?          // nil only for the library's own centre
        var kind: Kind
        var title: String
        var position: CGPoint
        var radius: CGFloat
        /// Palette slot; -1 is the neutral colour of unfiled notebooks.
        var hue: Int
        /// Notebooks inside (folders, centre) or pages (notebooks).
        var count: Int
    }

    struct Edge: Sendable, Equatable { var a: Int; var b: Int; var weight: Int }

    var nodes: [Node] = []
    /// Centre to hubs, hubs and centre to their notebooks.
    var tree: [Edge] = []
    /// Page links between notebooks, projected onto this level.
    var links: [Edge] = []
    var bounds: CGRect = .zero

    static let paletteCount = 8

    /// Palette slots for the folders of one parent. A folder's own id picks
    /// its slot, so it keeps its colour wherever it is drawn; the next free
    /// slot when a sibling has it already.
    static func hues(of siblings: [MapLibrary.FolderInfo]) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for id in siblings.map(\.id).sorted(by: { $0.uuidString < $1.uuidString }) {
            let wanted = id.uuidString.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0x7fffffff } % paletteCount
            let free = (0..<paletteCount).map { (wanted + $0) % paletteCount }.first { !out.values.contains($0) }
            out[id] = free ?? wanted
        }
        return out
    }

    static func notebookRadius(pages: Int) -> CGFloat { 8 + min(CGFloat(pages).squareRoot() * 1.4, 8) }
    static func hubRadius(notebooks: Int) -> CGFloat { 22 + min(CGFloat(notebooks).squareRoot() * 3, 14) }

    /// Sunflower placement: even spacing for any count, no rings to tune.
    static func spiral(_ index: Int, inner: CGFloat, spacing: CGFloat) -> CGPoint {
        let golden = 2.399963229728653
        let r = inner + spacing * CGFloat(Double(index).squareRoot())
        let angle = Double(index) * golden
        return CGPoint(x: r * CGFloat(cos(angle)), y: r * CGFloat(sin(angle)))
    }

    static func clusterRadius(count: Int, inner: CGFloat, spacing: CGFloat) -> CGFloat {
        count == 0 ? inner : inner + spacing * CGFloat(Double(count).squareRoot()) + 22
    }

    static func build(_ library: MapLibrary, level: UUID?) -> MapScene {
        let spacing: CGFloat = 34
        let folderByID = Dictionary(library.folders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Which folder at this level each folder sits under (itself, if it
        // is one of this level's).
        func hub(of folderID: UUID?) -> UUID?? {
            var current = folderID
            var seen = Set<UUID>()
            while let id = current, seen.insert(id).inserted {
                guard let folder = folderByID[id] else { return nil }
                if folder.parentID == level { return .some(id) }
                current = folder.parentID
            }
            return nil
        }
        func isInside(_ folderID: UUID?) -> Bool {   // at or below `level`
            if level == nil { return true }
            var current = folderID
            var seen = Set<UUID>()
            while let id = current, seen.insert(id).inserted {
                if id == level { return true }
                current = folderByID[id]?.parentID
            }
            return false
        }
        let sortTitle: (MapLibrary.NotebookInfo, MapLibrary.NotebookInfo) -> Bool = {
            ($0.title.lowercased(), $0.id.uuidString) < ($1.title.lowercased(), $1.id.uuidString)
        }
        let direct = library.notebooks.filter { $0.folderID == level }.sorted(by: sortTitle)
        let hubs = library.folders.filter { $0.parentID == level }
            .sorted { ($0.name.lowercased(), $0.id.uuidString) < ($1.name.lowercased(), $1.id.uuidString) }
        let hubHues = hues(of: hubs)
        var underHub: [UUID: [MapLibrary.NotebookInfo]] = [:]   // every notebook below a hub
        var directOfHub: [UUID: [MapLibrary.NotebookInfo]] = [:]
        for notebook in library.notebooks where notebook.folderID != level && isInside(notebook.folderID) {
            guard let h = hub(of: notebook.folderID), let hubID = h else { continue }
            underHub[hubID, default: []].append(notebook)
            if notebook.folderID == hubID { directOfHub[hubID, default: []].append(notebook) }
        }

        var scene = MapScene()
        var notebookNode: [UUID: Int] = [:]
        var hubNode: [UUID: Int] = [:]

        let centreHue = level.flatMap { id in
            hues(of: library.folders.filter { $0.parentID == folderByID[id]?.parentID })[id]
        } ?? -1
        let centreR: CGFloat = 34
        let totalInside = direct.count + underHub.values.reduce(0) { $0 + $1.count }
        scene.nodes.append(Node(id: level, kind: .center,
                                title: level.flatMap { folderByID[$0]?.name } ?? "Library",
                                position: .zero, radius: centreR, hue: centreHue, count: totalInside))
        for (k, notebook) in direct.enumerated() {
            let p = spiral(k, inner: centreR + 40, spacing: spacing)
            notebookNode[notebook.id] = scene.nodes.count
            scene.tree.append(Edge(a: 0, b: scene.nodes.count, weight: 1))
            scene.nodes.append(Node(id: notebook.id, kind: .notebook, title: notebook.title, position: p,
                                    radius: notebookRadius(pages: notebook.pageCount), hue: centreHue,
                                    count: notebook.pageCount))
        }

        // Hubs on a ring, each given an arc as wide as its cluster.
        let centreCluster = clusterRadius(count: direct.count, inner: centreR + 40, spacing: spacing)
        let clusters = hubs.map { hub -> CGFloat in
            let r = hubRadius(notebooks: underHub[hub.id]?.count ?? 0)
            return clusterRadius(count: directOfHub[hub.id]?.count ?? 0, inner: r + 30, spacing: spacing * 0.85)
        }
        let gap: CGFloat = 46
        let circumference = clusters.reduce(0) { $0 + 2 * $1 + gap }
        // Shares of the circle by cluster size; then the radius grows until
        // neighbours' clusters clear each other along the chord, not the arc.
        let shares = clusters.map { Double((2 * $0 + gap) / max(circumference, 1)) * 2 * .pi }
        var ring = max(centreCluster + (clusters.max() ?? 0) + gap, circumference / (2 * .pi))
        if hubs.count > 1 {
            for _ in 0..<60 {
                let fits = hubs.indices.allSatisfy { i in
                    let j = (i + 1) % hubs.count
                    let between = (shares[i] + shares[j]) / 2
                    return 2 * ring * CGFloat(sin(min(between, .pi) / 2)) >= clusters[i] + clusters[j] + gap / 2
                }
                if fits { break }
                ring *= 1.1
            }
        }
        var angle = -Double.pi / 2
        for (i, hub) in hubs.enumerated() {
            let share = shares[i]
            let mid = hubs.count == 1 ? angle : angle + share / 2
            angle += share
            let centre = CGPoint(x: ring * CGFloat(cos(mid)), y: ring * CGFloat(sin(mid)))
            let inside = underHub[hub.id] ?? []
            let r = hubRadius(notebooks: inside.count)
            let hueIndex = hubHues[hub.id] ?? 0
            let hubIndex = scene.nodes.count
            hubNode[hub.id] = hubIndex
            scene.tree.append(Edge(a: 0, b: hubIndex, weight: 1))
            scene.nodes.append(Node(id: hub.id, kind: .folder, title: hub.name.isEmpty ? "Untitled Folder" : hub.name,
                                    position: centre, radius: r, hue: hueIndex, count: inside.count))
            for (k, notebook) in (directOfHub[hub.id] ?? []).sorted(by: sortTitle).enumerated() {
                let offset = spiral(k, inner: r + 30, spacing: spacing * 0.85)
                notebookNode[notebook.id] = scene.nodes.count
                scene.tree.append(Edge(a: hubIndex, b: scene.nodes.count, weight: 1))
                scene.nodes.append(Node(id: notebook.id, kind: .notebook, title: notebook.title,
                                        position: CGPoint(x: centre.x + offset.x, y: centre.y + offset.y),
                                        radius: notebookRadius(pages: notebook.pageCount) * 0.85, hue: hueIndex,
                                        count: notebook.pageCount))
            }
        }

        // Links, each end drawn at whatever stands for its notebook here.
        let folderOfNotebook = Dictionary(library.notebooks.map { ($0.id, $0.folderID) }, uniquingKeysWith: { a, _ in a })
        func node(for notebookID: UUID) -> Int? {
            if let n = notebookNode[notebookID] { return n }
            guard let folderID = folderOfNotebook[notebookID], isInside(folderID),
                  let h = hub(of: folderID), let hubID = h else { return nil }
            return hubNode[hubID]
        }
        var weights: [[Int]: Int] = [:]
        for pair in library.notebookLinks {
            guard let a = node(for: pair.a), let b = node(for: pair.b), a != b else { continue }
            weights[[min(a, b), max(a, b)], default: 0] += 1
        }
        scene.links = weights.map { Edge(a: $0.key[0], b: $0.key[1], weight: $0.value) }
            .sorted { ($0.a, $0.b) < ($1.a, $1.b) }

        scene.bounds = scene.nodes.reduce(CGRect.null) {
            $0.union(CGRect(x: $1.position.x - $1.radius, y: $1.position.y - $1.radius,
                            width: $1.radius * 2, height: $1.radius * 2))
        }.insetBy(dx: -40, dy: -50)
        return scene
    }

    /// Indices of the nodes joined to `index` by a tree edge or a link.
    func neighbours(of index: Int) -> Set<Int> {
        var out: Set<Int> = [index]
        for e in tree + links {
            if e.a == index { out.insert(e.b) }
            if e.b == index { out.insert(e.a) }
        }
        return out
    }
}

// MARK: - Camera

nonisolated struct MapCamera: Equatable {
    /// The world point at the middle of the view.
    var center: CGPoint = .zero
    var scale: CGFloat = 1

    static let minScale: CGFloat = 0.08
    static let maxScale: CGFloat = 4

    func screen(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: (p.x - center.x) * scale + size.width / 2, y: (p.y - center.y) * scale + size.height / 2)
    }

    func world(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: (p.x - size.width / 2) / scale + center.x, y: (p.y - size.height / 2) / scale + center.y)
    }

    static func fitting(_ rect: CGRect, in size: CGSize, insets: EdgeInsets = .init()) -> MapCamera {
        guard !rect.isNull, rect.width > 0, rect.height > 0, size.width > 0, size.height > 0 else { return MapCamera() }
        let w = max(size.width - insets.leading - insets.trailing, 50)
        let h = max(size.height - insets.top - insets.bottom, 50)
        let scale = min(max(min(w / rect.width, h / rect.height), minScale), 2.2)
        // Shift so the rect sits in the middle of the inset area.
        let dx = (insets.leading - insets.trailing) / 2 / scale
        let dy = (insets.top - insets.bottom) / 2 / scale
        return MapCamera(center: CGPoint(x: rect.midX - dx, y: rect.midY - dy), scale: scale)
    }
}

// MARK: - View

/// The Map: the library as glowing folder hubs with their notebooks around
/// them. Tap a folder to go into it, tap a notebook to see it, tap it again
/// (or Open) to open it, drag a notebook onto a folder to file it there.
/// Pinch to zoom, drag the background to pan. Nothing animates while you
/// aren't touching it, so it costs nothing sitting on screen.
struct LibraryMapView<ItemMenu: View>: View {
    let library: MapLibrary
    /// The folder the map is in; nil is the whole library.
    @Binding var level: UUID?
    /// The same menu the grid shows for a folder or a notebook.
    @ViewBuilder var menu: (UUID) -> ItemMenu
    var onOpen: (UUID) -> Void
    var onMove: (_ notebook: UUID, _ folder: UUID?) -> Void

    @State private var scene = MapScene()
    @State private var camera = MapCamera()
    @State private var size: CGSize = .zero
    @State private var selected: Int?
    @State private var gesture: GestureMode?
    @State private var zoomStart: MapCamera?
    /// These go false when the system cancels a gesture, which never calls `onEnded`.
    @GestureState private var isDragging = false
    @GestureState private var isZooming = false
    @State private var dropTarget: Int?
    @State private var didStart = false
    /// Panned or zoomed by hand since the last fit: then new items do not
    /// move the camera.
    @State private var cameraMoved = false

    private enum GestureMode: Equatable {
        case pan(MapCamera)
        /// By id: an index would point at another node after a sync rebuilds the scene.
        case node(UUID, CGPoint)
    }

    private var insets: EdgeInsets { EdgeInsets(top: 24, leading: 24, bottom: selected == nil ? 100 : 160, trailing: 24) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MapCanvas(scene: scene, camera: camera, selected: selected, dragging: dragging,
                          dropTarget: dropTarget)
                    .gesture(dragGesture, including: .all)
                    .simultaneousGesture(magnifyGesture)
                    .simultaneousGesture(tapGesture)
                    .accessibilityHidden(true)
                // For VoiceOver: the canvas is one picture. Not laid out
                // while a finger moves the map.
                if gesture == nil && zoomStart == nil { accessibilityNodes }
                overlayChrome
            }
            .onAppear {
                size = geo.size
                guard !didStart else { return }
                didStart = true
                rebuild(fit: true)
            }
            .onChange(of: geo.size) { _, new in
                size = new
                camera = MapCamera.fitting(scene.bounds, in: new, insets: insets)
            }
        }
        .background(MapCanvas.background)
        .onChange(of: library) { _, _ in
            rebuild(fit: false)
            if !cameraMoved { refit() }
        }
        .onChange(of: isDragging) { _, now in
            if !now { gesture = nil; dropTarget = nil }
        }
        .onChange(of: isZooming) { _, now in
            if !now { zoomStart = nil }
        }
    }

    private var dragging: (index: Int, at: CGPoint)? {
        if case .node(let id, let p)? = gesture, let i = scene.nodes.firstIndex(where: { $0.id == id }) { return (i, p) }
        return nil
    }

    // MARK: Chrome

    private var path: [MapLibrary.FolderInfo] {
        var out: [MapLibrary.FolderInfo] = []
        var current = level
        var seen = Set<UUID>()
        while let id = current, seen.insert(id).inserted, let f = library.folders.first(where: { $0.id == id }) {
            out.insert(f, at: 0)
            current = f.parentID
        }
        return out
    }

    /// All at the bottom: the library's navigation bar takes touches in a
    /// strip below what it draws, so a button up there never got its taps.
    private var overlayChrome: some View {
        VStack(spacing: 12) {
            Spacer()
            if let selected, scene.nodes.indices.contains(selected), scene.nodes[selected].kind == .notebook {
                notebookCard(scene.nodes[selected])
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            }
            HStack(spacing: 8) {
                breadcrumbs
                if let level { itemMenu(level).accessibilityLabel("Folder Actions") }
                Spacer(minLength: 8)
                Button { refit() } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.85))
                .background(.ultraThinMaterial.opacity(0.6), in: Circle())
                .environment(\.colorScheme, .dark)
                .accessibilityLabel("Fit map")
            }
        }
        .padding(16)
    }

    private func itemMenu(_ id: UUID) -> some View {
        Menu { menu(id) } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 18))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .foregroundStyle(.white.opacity(0.85))
    }

    private var hint: String {
        if scene.nodes.count <= 1 { return "Nothing here yet" }
        return "Tap a folder to open it · drag a notebook onto a folder to move it"
    }

    private var breadcrumbs: some View {
        HStack(spacing: 4) {
                crumb("Library", id: nil, isLast: path.isEmpty)
                ForEach(Array(path.enumerated()), id: \.element.id) { i, folder in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.white.opacity(0.4))
                    crumb(folder.name.isEmpty ? "Untitled Folder" : folder.name, id: folder.id, isLast: i == path.count - 1)
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(.ultraThinMaterial.opacity(0.6), in: Capsule())
        .environment(\.colorScheme, .dark)
    }

    private func crumb(_ title: String, id: UUID?, isLast: Bool) -> some View {
        Button { go(to: id, zoomingIn: false) } label: {
            Text(title)
                .font(.subheadline.weight(isLast ? .semibold : .regular))
                .foregroundStyle(.white.opacity(isLast ? 1 : 0.65))
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .disabled(isLast)
    }

    private func notebookCard(_ node: MapScene.Node) -> some View {
        let info = node.id.flatMap { id in library.notebooks.first { $0.id == id } }
        let linked = scene.links.filter { $0.a == selected || $0.b == selected }.count
        return HStack(spacing: 14) {
            Circle()
                .fill(MapCanvas.color(node.hue))
                .frame(width: 14, height: 14)
                .shadow(color: MapCanvas.color(node.hue), radius: 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(node.title.isEmpty ? "Untitled" : node.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle(info: info, linked: linked))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let id = node.id { itemMenu(id).accessibilityLabel("Notebook Actions") }
            Button {
                if let id = node.id { onOpen(id) }
            } label: {
                Text("Open").font(.body.weight(.semibold)).padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .padding(14)
        .frame(maxWidth: 520)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func subtitle(info: MapLibrary.NotebookInfo?, linked: Int) -> String {
        guard let info else { return "" }
        var parts = ["\(info.pageCount) page\(info.pageCount == 1 ? "" : "s")",
                     "edited " + info.modifiedAt.formatted(.relative(presentation: .named))]
        if linked > 0 { parts.append("linked to \(linked)") }
        return parts.joined(separator: " · ")
    }

    private var accessibilityNodes: some View {
        ForEach(Array(scene.nodes.enumerated()), id: \.offset) { i, node in
            if node.kind != .center {
                let unit = node.kind == .folder ? "notebook" : "page"
                Color.clear
                    .frame(width: 44, height: 44)
                    .accessibilityElement()
                    .accessibilityLabel("\(node.kind == .folder ? "Folder" : "Notebook") \(node.title), \(node.count) \(unit)\(node.count == 1 ? "" : "s")")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { activate(i) }
                    .position(camera.screen(node.position, in: size))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Gestures

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                if gesture == nil {
                    if let i = hit(value.startLocation), scene.nodes[i].kind == .notebook, let id = scene.nodes[i].id {
                        gesture = .node(id, value.location)
                    } else {
                        gesture = .pan(camera)
                    }
                }
                switch gesture {
                case .pan(let start)?:
                    guard zoomStart == nil else { return }
                    cameraMoved = true
                    camera.center = CGPoint(x: start.center.x - value.translation.width / start.scale,
                                            y: start.center.y - value.translation.height / start.scale)
                case .node(let id, _)?:
                    gesture = .node(id, value.location)
                    guard let i = dragging?.index else { return }   // deleted by a sync mid-drag
                    let target = hit(value.location, excluding: i)
                    let newTarget = target.flatMap { scene.nodes[$0].kind == .notebook ? nil : $0 }
                    if newTarget != dropTarget {
                        dropTarget = newTarget
                        if newTarget != nil { UISelectionFeedbackGenerator().selectionChanged() }
                    }
                case nil: break
                }
            }
            .onEnded { _ in
                if case .node(let notebook, _)? = gesture, dragging != nil, let target = dropTarget {
                    let destination = scene.nodes[target].id   // nil: the library itself
                    if scene.nodes[target].kind == .folder || destination != nil || level != nil {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        selected = nil
                        onMove(notebook, destination)
                    }
                }
                gesture = nil
                dropTarget = nil
            }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .updating($isZooming) { _, state, _ in state = true }
            .onChanged { value in
                let start = zoomStart ?? camera
                cameraMoved = true
                if zoomStart == nil { zoomStart = camera }
                let anchor = CGPoint(x: value.startAnchor.x * size.width, y: value.startAnchor.y * size.height)
                let pinned = start.world(anchor, in: size)
                let scale = min(max(start.scale * value.magnification, MapCamera.minScale), MapCamera.maxScale)
                // Keep the world point under the fingers where it is.
                camera = MapCamera(center: CGPoint(x: pinned.x - (anchor.x - size.width / 2) / scale,
                                                   y: pinned.y - (anchor.y - size.height / 2) / scale),
                                   scale: scale)
            }
            .onEnded { _ in
                zoomStart = nil
                if case .pan? = gesture { gesture = .pan(camera) }
            }
    }

    private var tapGesture: some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                guard let i = hit(value.location) else {
                    withAnimation(.snappy) { selected = nil }
                    return
                }
                activate(i)
            }
    }

    private func activate(_ i: Int) {
        let node = scene.nodes[i]
        switch node.kind {
        case .folder:
            go(to: node.id, zoomingIn: true)
        case .center:
            guard level != nil else { return }
            go(to: path.dropLast().last?.id, zoomingIn: false)
        case .notebook:
            if selected == i, let id = node.id {
                onOpen(id)
            } else {
                withAnimation(.snappy) { selected = i }
            }
        }
    }

    private func hit(_ point: CGPoint, excluding: Int? = nil) -> Int? {
        var best: (Int, CGFloat)?
        for (i, node) in scene.nodes.enumerated() where i != excluding {
            let p = camera.screen(node.position, in: size)
            let d = hypot(p.x - point.x, p.y - point.y)
            let reach = max(node.radius * camera.scale, 22)
            if d <= reach, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    // MARK: Levels

    private func go(to folder: UUID?, zoomingIn: Bool) {
        let from = level
        level = folder
        cameraMoved = false
        selected = nil
        scene = MapScene.build(library, level: folder)
        let fit = MapCamera.fitting(scene.bounds, in: size, insets: insets)
        // Into a folder: the new level grows out of the middle. Back out:
        // it settles in from close up on the folder you left.
        if zoomingIn {
            camera = MapCamera(center: fit.center, scale: fit.scale * 0.35)
        } else {
            let anchor = scene.nodes.first { $0.id == from && $0.kind == .folder }?.position ?? fit.center
            camera = MapCamera(center: anchor, scale: min(fit.scale * 2.5, MapCamera.maxScale))
        }
        withAnimation(.spring(duration: 0.55, bounce: 0.12)) { camera = fit }
    }

    private func refit() {
        cameraMoved = false
        withAnimation(.snappy) { camera = .fitting(scene.bounds, in: size, insets: insets) }
    }

    private func rebuild(fit: Bool) {
        // A folder that went away (deleted, synced away) takes you back to the library.
        var here = level
        if let id = here, !library.folders.contains(where: { $0.id == id }) {
            here = nil
            level = nil
        }
        let selectedID = selected.flatMap { scene.nodes.indices.contains($0) ? scene.nodes[$0].id : nil }
        scene = MapScene.build(library, level: here)
        dropTarget = nil
        selected = selectedID.flatMap { id in scene.nodes.firstIndex { $0.id == id && $0.kind == .notebook } }
        if fit { camera = MapCamera.fitting(scene.bounds, in: size, insets: insets) }
    }
}

/// Draws one frame. `Animatable` on the camera, so a camera change inside
/// `withAnimation` redraws frame by frame and then stops.
private struct MapCanvas: View, Animatable {
    var scene: MapScene
    var camera: MapCamera
    var selected: Int?
    var dragging: (index: Int, at: CGPoint)?
    var dropTarget: Int?

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { .init(.init(camera.center.x, camera.center.y), camera.scale) }
        set {
            camera.center = CGPoint(x: newValue.first.first, y: newValue.first.second)
            camera.scale = newValue.second
        }
    }

    static let background = Color(red: 0.02, green: 0.035, blue: 0.07)

    /// Neon on navy, picked to stay apart from each other.
    static let palette: [Color] = [
        Color(red: 0.30, green: 0.80, blue: 1.00),  // cyan
        Color(red: 0.62, green: 0.48, blue: 1.00),  // violet
        Color(red: 1.00, green: 0.50, blue: 0.70),  // pink
        Color(red: 0.35, green: 0.95, blue: 0.65),  // mint
        Color(red: 1.00, green: 0.72, blue: 0.30),  // amber
        Color(red: 0.45, green: 0.60, blue: 1.00),  // blue
        Color(red: 1.00, green: 0.42, blue: 0.38),  // coral
        Color(red: 0.80, green: 0.95, blue: 0.35),  // lime
    ]

    static func color(_ hue: Int) -> Color {
        hue < 0 ? Color(red: 0.78, green: 0.86, blue: 0.95) : palette[hue % palette.count]
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            draw(in: &context, size: size)
        }
        .contentShape(Rectangle())
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let s = camera.scale
        let nodes = scene.nodes
        guard !nodes.isEmpty else { return }
        var positions = nodes.map { camera.screen($0.position, in: size) }
        if let dragging { positions[dragging.index] = dragging.at }

        // Holographic rings around the centre.
        let c = positions[0]
        for k in 1...4 {
            let r = CGFloat(k) * 160 * s
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(.white.opacity(0.035)), lineWidth: 1)
        }

        let focus: Set<Int>? = selected.map(scene.neighbours(of:))
        func alpha(_ i: Int) -> Double {
            if let focus { return focus.contains(i) ? 1 : 0.22 }
            return 1
        }

        // Tree edges: quiet.
        for e in scene.tree {
            var p = Path()
            p.move(to: positions[e.a]); p.addLine(to: positions[e.b])
            let a = min(alpha(e.a), alpha(e.b))
            context.stroke(p, with: .color(Self.color(nodes[e.b].hue).opacity(0.22 * a)), lineWidth: max(0.6, 1 * min(s, 1.5)))
        }
        // Links: bright, curved, heavier with more links.
        for e in scene.links {
            let a = positions[e.a], b = positions[e.b]
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let dx = b.x - a.x, dy = b.y - a.y
            let control = CGPoint(x: mid.x - dy * 0.18, y: mid.y + dx * 0.18)
            var p = Path()
            p.move(to: a); p.addQuadCurve(to: b, control: control)
            let lit = focus.map { $0.contains(e.a) && $0.contains(e.b) && (e.a == selected || e.b == selected) } ?? true
            let width = (1 + min(CGFloat(e.weight), 6) * 0.5) * min(max(s, 0.5), 1.5)
            context.stroke(p, with: .color(.white.opacity(lit ? 0.55 : 0.08)), lineWidth: width)
        }

        // Nodes: glow, core, rim.
        for (i, node) in nodes.enumerated() {
            let p = positions[i]
            let r = max(node.radius * s, node.kind == .notebook ? 3 : 6)
            guard p.x > -r * 4, p.y > -r * 4, p.x < size.width + r * 4, p.y < size.height + r * 4 else { continue }
            let color = Self.color(node.hue)
            let a = alpha(i)
            let glow = r * (node.kind == .notebook ? 2.4 : 2.8)
            context.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.45 * a), color.opacity(0)]),
                                               center: p, startRadius: r * 0.6, endRadius: glow))
            let core = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            switch node.kind {
            case .notebook:
                context.fill(core, with: .color(color.opacity(0.9 * a)))
            case .folder, .center:
                context.fill(core, with: .color(color.opacity(0.18 * a)))
                context.stroke(core, with: .color(color.opacity(0.95 * a)), lineWidth: max(1.5, 2.5 * min(s, 1.2)))
                let inner = r * 0.42
                context.fill(Path(ellipseIn: CGRect(x: p.x - inner, y: p.y - inner, width: inner * 2, height: inner * 2)),
                             with: .color(color.opacity(0.85 * a)))
            }
            if i == selected || i == dropTarget {
                let ring = r + 5
                context.stroke(Path(ellipseIn: CGRect(x: p.x - ring, y: p.y - ring, width: ring * 2, height: ring * 2)),
                               with: .color(.white.opacity(0.9)), lineWidth: 2)
            }
        }

        // Labels last, so no glow sits on them.
        for (i, node) in nodes.enumerated() {
            let a = alpha(i)
            let showsLabel = node.kind != .notebook || s > 0.75 || i == selected
                || (focus?.contains(i) ?? false)
            guard showsLabel, a > 0.3 else { continue }
            let p = positions[i]
            let r = max(node.radius * s, 3)
            let title = node.title.isEmpty ? (node.kind == .folder ? "Untitled Folder" : "Untitled") : node.title
            let short = title.count > 26 ? String(title.prefix(24)) + "…" : title
            var text = Text(short).foregroundColor(.white.opacity(0.92 * a))
            text = node.kind == .notebook ? text.font(.system(size: 11)) : text.font(.system(size: 14, weight: .semibold))
            context.draw(text, at: CGPoint(x: p.x, y: p.y + r + 4), anchor: .top)
            if node.kind != .notebook {
                let sub = "\(node.count) notebook\(node.count == 1 ? "" : "s")"
                context.draw(Text(sub).font(.system(size: 10)).foregroundColor(.white.opacity(0.5 * a)),
                             at: CGPoint(x: p.x, y: p.y + r + 22), anchor: .top)
            }
        }
    }
}
