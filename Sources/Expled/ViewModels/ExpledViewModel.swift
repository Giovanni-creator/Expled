import AppKit
import Foundation
import SwiftUI

enum ViewMode: String, CaseIterable {
    case depth3D = "3D"
    case list2D = "Lista"
}

enum CameraMode: String {
    case frontalDepth
    case topDownMap
}

struct ZoomAction: Equatable {
    let id = UUID()
    let delta: CGFloat
}

enum PocketMapDropMode: String, Equatable {
    case none
    case move
    case copy
}

enum ActiveModal: Identifiable {
    case newFolder
    case newFile
    case rename(FileItem)
    case groupPocket(URL)

    var id: String {
        switch self {
        case .newFolder: return "newFolder"
        case .newFile: return "newFile"
        case .rename(let item): return "rename-\(item.url.path)"
        case .groupPocket(let dest): return "groupPocket-\(dest.path)"
        }
    }
}

@MainActor
final class FolderTreeNode: Identifiable, ObservableObject {
    let id: URL
    let url: URL
    let name: String
    @Published var isExpanded: Bool = false
    @Published var children: [FolderTreeNode]? = nil

    init(url: URL, name: String? = nil) {
        let standardized = url.standardizedFileURL
        self.id = standardized
        self.url = standardized
        if let name {
            self.name = name
        } else {
            self.name = standardized.path == "/" ? "Macintosh HD" : standardized.lastPathComponent
        }
    }
}

@MainActor
final class ExpledViewModel: ObservableObject {
    @Published var treeRoot: FolderTreeNode = FolderTreeNode(url: FileManager.default.homeDirectoryForCurrentUser)
    @Published var depthStack: [DepthLayer] = []
    @Published var activeDepthIndex: Int = 0
    @Published var selectedItem: FileItem?
    @Published var hoveredItem: FileItem?

    @Published var viewMode: ViewMode = .depth3D
    @Published var cameraMode: CameraMode = .frontalDepth
    @Published var theme: VisualTheme = {
        if let saved = UserDefaults.standard.string(forKey: "expled.visualTheme"),
           let parsed = VisualTheme(rawValue: saved) {
            return parsed
        }
        return .matteDark
    }() {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "expled.visualTheme")
        }
    }
    @Published var spatialLens: SpatialLens = .normal {
        didSet {
            if spatialLens == .size {
                computeMetricsForActiveLayer()
            } else if spatialLens == .duplicates {
                if duplicateScanRoot != treeRoot.url.standardizedFileURL && !isScanningDuplicates {
                    scanDuplicatesNow()
                }
            }
        }
    }
    @Published var topographyMetric: TopographyMetric = .activity {
        didSet {
            if cameraMode == .topDownMap {
                if topographyMetric == .duplicates {
                    if duplicateScanRoot != treeRoot.url.standardizedFileURL && !isScanningDuplicates {
                        scanDuplicatesNow()
                    }
                } else {
                    computeMetricsForMapBranches()
                }
            }
        }
    }
    @Published var showInspector: Bool = true
    @Published var sidebarWidth: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "expled.sidebarWidth")
        return saved > 0 ? CGFloat(min(480, max(190, saved))) : 265
    }() {
        didSet {
            UserDefaults.standard.set(Double(sidebarWidth), forKey: "expled.sidebarWidth")
        }
    }
    @Published var inspectorWidth: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "expled.inspectorWidth")
        return saved > 0 ? CGFloat(min(640, max(260, saved))) : 350
    }() {
        didSet {
            UserDefaults.standard.set(Double(inspectorWidth), forKey: "expled.inspectorWidth")
        }
    }

    // Superpower 1: Rayos X en profundidad (Peek-Through)
    @Published var xRayFolderURL: URL?
    @Published var xRayItems: [FileItem] = []

    // Superpower 3: Bolsillo Espacial (Multi-folder Teleport Tray)
    @Published var pocketItems: [FileItem] = []
    @Published var isPocketExpanded: Bool = true
    @Published var pocketMapDropMode: PocketMapDropMode = .none

    // Full Map depth expansion & loading state (slider 1..12)
    @Published var mapMaxDepth: Int = 3 {
        didSet {
            let clamped = max(1, min(12, mapMaxDepth))
            if clamped != mapMaxDepth {
                mapMaxDepth = clamped
                return
            }
            if cameraMode == .topDownMap {
                prepareTopDownMapBranches(debounced: true)
            }
        }
    }
    @Published var isLoadingMapBranches: Bool = false
    @Published var mapDiscoveredCount: Int = 0
    @Published var mapStructureRevision: Int = 0

    // Cached folder metrics for Size Lens & Topographic 3D Map
    @Published var folderMetricsCache: [URL: FolderMetrics] = [:]
    @Published var metricsRevision: Int = 0

    // Duplicate File Detector (3-stage SHA-256)
    @Published var duplicateIndex: DuplicateIndex = .empty
    @Published var isScanningDuplicates: Bool = false
    @Published var duplicateScanRoot: URL? = nil
    @Published var duplicateRevision: Int = 0
    @Published var showHiddenFiles: Bool = false {
        didSet { reloadCurrentLayer() }
    }
    @Published var sortOption: SortOption = .name {
        didSet { reloadCurrentLayer() }
    }
    @Published var sortAscending: Bool = true {
        didSet { reloadCurrentLayer() }
    }

    // Search & filter (defaults to recursive hybrid search so typing always finds subfolder matches too!)
    @Published var searchQuery: String = "" {
        didSet { handleSearchChange() }
    }
    @Published var isRecursiveSearch: Bool = true {
        didSet { handleSearchChange() }
    }
    @Published var recursiveResults: [FileItem] = []
    @Published var isSearching: Bool = false

    // Clipboard
    @Published var clipboard: ClipboardOperation?

    // Preview & integrated editor
    @Published var previewImage: NSImage?
    @Published var editorText: String = ""
    @Published var originalEditorText: String = ""
    @Published var editorError: String?
    @Published var folderPreviewItems: [FileItem] = []

    // UI feedback & modals
    @Published var activeModal: ActiveModal?
    @Published var modalInputText: String = ""
    @Published var statusToast: String?
    @Published var errorToast: String?
    @Published var needsFullDiskAccessHint: Bool = false
    @Published var cameraResetToken: UUID = UUID()
    @Published var zoomAction: ZoomAction?
    @Published var volumes: [URL] = []

    private let service = FileSystemService.shared
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var metricsTask: Task<Void, Never>?
    private var mapDiscoveryTask: Task<Void, Never>?
    private var duplicateScanTask: Task<Void, Never>?

    var currentLayer: DepthLayer? {
        guard depthStack.indices.contains(activeDepthIndex) else { return depthStack.last }
        return depthStack[activeDepthIndex]
    }

    var currentURL: URL {
        currentLayer?.url ?? FileManager.default.homeDirectoryForCurrentUser
    }

    var displayedItems: [FileItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = currentLayer?.items ?? []
        if query.isEmpty {
            return base
        }
        let lower = query.lowercased()
        let localMatches = base.filter { $0.name.lowercased().contains(lower) }
        if !isRecursiveSearch {
            return localMatches
        }
        // Hybrid merge: instant local hits first, then deduplicated subfolder matches
        var seen = Set(localMatches.map { $0.url.standardizedFileURL })
        var combined = localMatches
        for hit in recursiveResults {
            let std = hit.url.standardizedFileURL
            if seen.insert(std).inserted {
                combined.append(hit)
            }
        }
        return combined
    }

    var isEditorDirty: Bool {
        selectedItem?.isEditableText == true && editorText != originalEditorText
    }

    var breadcrumbs: [URL] {
        let components = currentURL.standardizedFileURL.pathComponents
        guard !components.isEmpty else { return [URL(fileURLWithPath: "/")] }
        var crumbs: [URL] = []
        var running = URL(fileURLWithPath: "/")
        for comp in components {
            if comp == "/" {
                crumbs.append(running)
            } else {
                running = running.appendingPathComponent(comp)
                crumbs.append(running)
            }
        }
        return crumbs
    }

    init() {
        volumes = service.mountedVolumes()
        let home = FileManager.default.homeDirectoryForCurrentUser
        jumpToRoot(url: home)
    }

    // MARK: - Navigation in Z-Depth

    func jumpToRoot(url: URL) {
        let standardized = url.standardizedFileURL
        do {
            let items = try service.listDirectory(
                at: standardized,
                showHidden: showHiddenFiles,
                sortBy: sortOption,
                ascending: sortAscending
            )
            let layer = DepthLayer(
                id: UUID(),
                url: standardized,
                title: folderTitle(for: standardized),
                items: items,
                depthIndex: 0
            )
            depthStack = [layer]
            activeDepthIndex = 0
            rebuildTreeRoot(at: standardized)
            clearSelectionAndSearch()
            needsFullDiskAccessHint = false
            volumes = service.mountedVolumes()
        } catch {
            handleError(error)
        }
    }

    func jumpDirectlyTo(url: URL) {
        let target = url.standardizedFileURL
        let rootURL = treeRoot.url.standardizedFileURL

        // If target is inside the current vertical tree root, build the full Z-depth chain
        // so the user skips intermediate clicks while keeping all Z layers behind them!
        let rootPath = rootURL.path == "/" ? "/" : rootURL.path + "/"
        if target.path == rootURL.path {
            jumpToRoot(url: rootURL)
            return
        }

        if target.path.hasPrefix(rootPath) {
            let relative = String(target.path.dropFirst(rootPath.count))
            let parts = relative.split(separator: "/").map(String.init)

            var newStack: [DepthLayer] = []
            var cursor = rootURL

            // Layer 0 (root)
            if let rootItems = try? service.listDirectory(at: cursor, showHidden: showHiddenFiles, sortBy: sortOption, ascending: sortAscending) {
                newStack.append(DepthLayer(id: UUID(), url: cursor, title: folderTitle(for: cursor), items: rootItems, depthIndex: 0))
            }

            // Intermediate & final layers
            for (idx, part) in parts.enumerated() {
                cursor = cursor.appendingPathComponent(part).standardizedFileURL
                let isFinal = (idx == parts.count - 1)
                if isFinal {
                    do {
                        let items = try service.listDirectory(at: cursor, showHidden: showHiddenFiles, sortBy: sortOption, ascending: sortAscending)
                        newStack.append(DepthLayer(id: UUID(), url: cursor, title: folderTitle(for: cursor), items: items, depthIndex: newStack.count))
                    } catch {
                        handleError(error)
                        return
                    }
                } else {
                    let items = (try? service.listDirectory(at: cursor, showHidden: showHiddenFiles, sortBy: sortOption, ascending: sortAscending)) ?? []
                    newStack.append(DepthLayer(id: UUID(), url: cursor, title: folderTitle(for: cursor), items: items, depthIndex: newStack.count))
                }
            }

            depthStack = newStack
            activeDepthIndex = max(0, newStack.count - 1)
            syncTreeExpansion(to: target)
            clearSelectionAndSearch()
            needsFullDiskAccessHint = false
            return
        }

        // Outside current tree root: re-root cleanly
        jumpToRoot(url: target)
    }

    func toggleTreeNode(_ node: FolderTreeNode) {
        if node.isExpanded {
            node.isExpanded = false
            return
        }
        loadChildrenIfNeeded(for: node)
        node.isExpanded = true
    }

    func refreshTreeNode(_ node: FolderTreeNode) {
        let subdirs = service.listSubdirectories(at: node.url, showHidden: showHiddenFiles)
        let existingByURL = Dictionary(uniqueKeysWithValues: (node.children ?? []).map { ($0.url, $0) })
        node.children = subdirs.map { existingByURL[$0.standardizedFileURL] ?? FolderTreeNode(url: $0) }
    }

    private func loadChildrenIfNeeded(for node: FolderTreeNode) {
        if node.children == nil {
            refreshTreeNode(node)
        }
    }

    private func rebuildTreeRoot(at url: URL) {
        let root = FolderTreeNode(url: url, name: folderTitle(for: url))
        refreshTreeNode(root)
        root.isExpanded = true
        treeRoot = root
    }

    func syncTreeExpansion(to targetURL: URL) {
        let target = targetURL.standardizedFileURL
        let root = treeRoot
        let rootPath = root.url.path == "/" ? "/" : root.url.path + "/"
        guard target.path.hasPrefix(rootPath) else { return }

        let relative = String(target.path.dropFirst(rootPath.count))
        let parts = relative.split(separator: "/").map(String.init)
        var cursorNode = root
        cursorNode.isExpanded = true
        loadChildrenIfNeeded(for: cursorNode)

        var runningURL = root.url
        for part in parts {
            runningURL = runningURL.appendingPathComponent(part).standardizedFileURL
            loadChildrenIfNeeded(for: cursorNode)
            if let child = cursorNode.children?.first(where: { $0.url == runningURL }) {
                child.isExpanded = true
                loadChildrenIfNeeded(for: child)
                cursorNode = child
            } else {
                break
            }
        }
    }

    func diveInto(_ item: FileItem) {
        guard item.isNavigableFolder else {
            openDefault(item)
            return
        }
        diveInto(url: item.url)
    }

    func diveInto(url: URL) {
        let target = url.standardizedFileURL
        do {
            let items = try service.listDirectory(
                at: target,
                showHidden: showHiddenFiles,
                sortBy: sortOption,
                ascending: sortAscending
            )

            // If target already exists in current stack, glide straight to it
            if let existingIndex = depthStack.firstIndex(where: { $0.url == target }) {
                depthStack[existingIndex].items = items
                activeDepthIndex = existingIndex
                clearSelectionAndSearch()
                needsFullDiskAccessHint = false
                return
            }

            // Trim any forward layers beyond current active index
            if activeDepthIndex < depthStack.count - 1 {
                depthStack = Array(depthStack.prefix(activeDepthIndex + 1))
            }

            let nextDepth = (depthStack.last?.depthIndex ?? -1) + 1
            let newLayer = DepthLayer(
                id: UUID(),
                url: target,
                title: folderTitle(for: target),
                items: items,
                depthIndex: nextDepth
            )
            depthStack.append(newLayer)
            activeDepthIndex = depthStack.count - 1
            syncTreeExpansion(to: target)
            clearSelectionAndSearch()
            needsFullDiskAccessHint = false
        } catch {
            handleError(error)
        }
    }

    func stepBackInDepth() {
        if activeDepthIndex > 0 {
            activeDepthIndex -= 1
            reloadCurrentLayer()
            selectedItem = nil
            clearPreview()
            return
        }

        // At layer 0: climb to parent directory if not at "/"
        let current = currentURL.standardizedFileURL
        guard current.path != "/" else { return }
        let parent = current.deletingLastPathComponent().standardizedFileURL
        if parent.path != current.path {
            jumpToRoot(url: parent)
        }
    }

    func stepForwardInDepth() {
        guard activeDepthIndex < depthStack.count - 1 else { return }
        activeDepthIndex += 1
        reloadCurrentLayer()
        selectedItem = nil
        clearPreview()
    }

    func jumpToDepthLayer(index: Int) {
        guard depthStack.indices.contains(index) else { return }
        activeDepthIndex = index
        reloadCurrentLayer()
        selectedItem = nil
        clearPreview()
    }

    func navigateToBreadcrumb(_ url: URL) {
        let target = url.standardizedFileURL
        if let idx = depthStack.firstIndex(where: { $0.url == target }) {
            jumpToDepthLayer(index: idx)
        } else {
            jumpToRoot(url: target)
        }
    }

    func reloadCurrentLayer() {
        guard depthStack.indices.contains(activeDepthIndex) else { return }
        let url = depthStack[activeDepthIndex].url
        do {
            let items = try service.listDirectory(
                at: url,
                showHidden: showHiddenFiles,
                sortBy: sortOption,
                ascending: sortAscending
            )
            depthStack[activeDepthIndex].items = items
            if let sel = selectedItem {
                if let refreshed = items.first(where: { $0.url == sel.url }) {
                    selectedItem = refreshed
                } else {
                    selectedItem = nil
                    clearPreview()
                }
            }
            needsFullDiskAccessHint = false
        } catch {
            handleError(error)
        }
    }

    func resetCamera() {
        cameraResetToken = UUID()
    }

    func zoomIn() {
        zoomAction = ZoomAction(delta: -1)
    }

    func zoomOut() {
        zoomAction = ZoomAction(delta: 1)
    }

    func toggleCameraMode() {
        if cameraMode == .frontalDepth {
            closeXRay()
            pocketMapDropMode = .none
            cameraMode = .topDownMap
            prepareTopDownMapBranches()
        } else {
            pocketMapDropMode = .none
            cameraMode = .frontalDepth
            if spatialLens == .size {
                computeMetricsForActiveLayer()
            }
        }
    }

    func selectFromTopDownMap(url: URL) {
        // If user enabled "Soltar Bolsillo en torre" inside the Map, drop items straight into the clicked branch!
        switch pocketMapDropMode {
        case .move:
            movePocketItems(to: url)
            pocketMapDropMode = .none
            return
        case .copy:
            copyPocketItems(to: url)
            pocketMapDropMode = .none
            return
        case .none:
            break
        }

        jumpDirectlyTo(url: url)
        cameraMode = .frontalDepth
        if spatialLens == .size {
            computeMetricsForActiveLayer()
        }
    }

    /// Discovers multi-level branches asynchronously across the current tree root so the 2D/3D Map
    /// reveals the full navigable branch hierarchy (1..12 levels, up to 500 nodes for smooth GPU performance).
    func prepareTopDownMapBranches(debounced: Bool = false) {
        mapDiscoveryTask?.cancel()
        isLoadingMapBranches = true
        let rootNode = treeRoot
        let rootURL = rootNode.url.standardizedFileURL
        let depth = max(1, min(12, mapMaxDepth))
        let hidden = showHiddenFiles

        mapDiscoveryTask = Task {
            if debounced {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if Task.isCancelled { return }
            }
            let discovered = await service.discoverDirectoryTree(
                rootURL: rootURL,
                maxDepth: depth,
                showHidden: hidden,
                maxNodes: 500
            )
            if Task.isCancelled { return }

            let totalNodes = discovered.values.reduce(1) { $0 + $1.count }
            self.mapDiscoveredCount = totalNodes
            self.applyDiscoveredTree(discovered, to: rootNode, currentDepth: 0, maxExpandDepth: depth)
            self.isLoadingMapBranches = false
            self.mapStructureRevision += 1
            self.computeMetricsForMapBranches()
        }
    }

    private func applyDiscoveredTree(_ discovered: [URL: [URL]], to node: FolderTreeNode, currentDepth: Int, maxExpandDepth: Int) {
        let url = node.url.standardizedFileURL
        if let childURLs = discovered[url] {
            let existingByURL = Dictionary(uniqueKeysWithValues: (node.children ?? []).map { ($0.url.standardizedFileURL, $0) })
            let merged = childURLs.map { existingByURL[$0] ?? FolderTreeNode(url: $0) }
            node.children = merged
            if currentDepth < maxExpandDepth {
                node.isExpanded = true
                for child in merged {
                    applyDiscoveredTree(discovered, to: child, currentDepth: currentDepth + 1, maxExpandDepth: maxExpandDepth)
                }
            } else {
                node.isExpanded = false
            }
        } else {
            node.isExpanded = currentDepth < maxExpandDepth
        }
    }

    /// Expands or collapses a specific branch directly inside the 2D/3D Map (loads 2 deeper levels on expand).
    func toggleBranchExpansionInMap(url: URL) {
        let target = url.standardizedFileURL
        guard let node = findTreeNode(in: treeRoot, matching: target) else { return }

        if node.isExpanded && (node.children?.isEmpty == false) {
            node.isExpanded = false
            mapStructureRevision += 1
            return
        }

        Task {
            let discovered = await service.discoverDirectoryTree(
                rootURL: target,
                maxDepth: 2,
                showHidden: showHiddenFiles,
                maxNodes: 80
            )
            self.applyDiscoveredTree(discovered, to: node, currentDepth: 0, maxExpandDepth: 2)
            self.mapStructureRevision += 1
            self.computeMetricsForMapBranches()
            self.showStatus("Rama «\(node.name)» expandida en el mapa")
        }
    }

    func focusBranchAsMapRoot(url: URL) {
        jumpToRoot(url: url)
        if cameraMode == .topDownMap {
            prepareTopDownMapBranches()
        }
    }

    func addFolderURLToPocket(_ url: URL) {
        if let item = service.makeFileItem(from: url.standardizedFileURL) {
            addToPocket(item)
        }
    }

    private func findTreeNode(in root: FolderTreeNode, matching url: URL) -> FolderTreeNode? {
        if root.url.standardizedFileURL == url { return root }
        for child in root.children ?? [] {
            if let found = findTreeNode(in: child, matching: url) {
                return found
            }
        }
        return nil
    }

    // MARK: - Superpower 1: Rayos X en Profundidad

    func toggleXRay(for item: FileItem? = nil) {
        let target = item ?? selectedItem
        guard let folder = target, folder.isNavigableFolder else {
            closeXRay()
            return
        }
        let stdURL = folder.url.standardizedFileURL
        if xRayFolderURL == stdURL {
            closeXRay()
            return
        }
        let children = (try? service.listDirectory(
            at: stdURL,
            showHidden: showHiddenFiles,
            sortBy: sortOption,
            ascending: sortAscending
        )) ?? []
        selectedItem = folder
        xRayFolderURL = stdURL
        xRayItems = Array(children.prefix(12))
    }

    func closeXRay() {
        xRayFolderURL = nil
        xRayItems = []
    }

    func activateXRayItem(_ item: FileItem) {
        let parentURL = xRayFolderURL
        closeXRay()
        if item.isNavigableFolder {
            jumpDirectlyTo(url: item.url)
        } else if let parentURL {
            jumpDirectlyTo(url: parentURL)
            if let match = currentLayer?.items.first(where: { $0.url == item.url }) {
                selectItem(match)
            } else {
                selectItem(item)
            }
        } else {
            openDefault(item)
        }
    }

    // MARK: - Superpower 2 & 4: Folder Metrics (Size Lens & Topographic Map)

    func effectiveSize(for item: FileItem) -> Int64 {
        if item.isNavigableFolder {
            return folderMetricsCache[item.url.standardizedFileURL]?.totalSize ?? 0
        }
        return item.size
    }

    func computeMetricsForActiveLayer() {
        let folders = displayedItems.filter { $0.isNavigableFolder }.map { $0.url.standardizedFileURL }
        let missing = folders.filter { folderMetricsCache[$0] == nil }
        guard !missing.isEmpty else { return }
        scheduleMetricsScan(urls: Array(missing.prefix(24)))
    }

    func computeMetricsForMapBranches() {
        var urls: [URL] = []
        func collect(_ node: FolderTreeNode, depth: Int) {
            urls.append(node.url.standardizedFileURL)
            guard depth < mapMaxDepth + 1, node.isExpanded, let children = node.children else { return }
            for child in children.prefix(24) {
                collect(child, depth: depth + 1)
            }
        }
        collect(treeRoot, depth: 0)
        let missing = urls.filter { folderMetricsCache[$0] == nil }
        guard !missing.isEmpty else { return }
        scheduleMetricsScan(urls: Array(missing.prefix(64)))
    }

    private func scheduleMetricsScan(urls: [URL]) {
        metricsTask?.cancel()
        metricsTask = Task {
            for url in urls {
                if Task.isCancelled { break }
                let metric = await service.computeFolderMetrics(at: url, maxEntries: 1800)
                if Task.isCancelled { break }
                self.folderMetricsCache[url] = metric
                self.metricsRevision += 1
            }
        }
    }

    // MARK: - Duplicate File Detector

    func scanDuplicatesNow(scopeRoot: URL? = nil) {
        let root = (scopeRoot ?? treeRoot.url).standardizedFileURL
        duplicateScanTask?.cancel()
        isScanningDuplicates = true
        duplicateScanRoot = root

        let hidden = showHiddenFiles
        duplicateScanTask = Task {
            let index = await service.scanDuplicates(in: root, showHidden: hidden, maxFiles: 18_000)
            if Task.isCancelled { return }
            self.duplicateIndex = index
            self.isScanningDuplicates = false
            self.duplicateRevision += 1

            if index.groupCount > 0 {
                self.showStatus("\(index.groupCount) grupos con copias · \(index.formattedWastedSpace) recuperables")
            } else {
                self.showStatus("No se encontraron archivos duplicados en «\(self.folderTitle(for: root))»")
            }
        }
    }

    func duplicateCount(for item: FileItem) -> Int {
        if item.isNavigableFolder {
            return duplicateCountInSubtree(of: item.url)
        }
        return duplicateIndex.copies(for: item.url).count
    }

    func duplicateCountInSubtree(of folderURL: URL) -> Int {
        let std = folderURL.standardizedFileURL
        let folderPrefix = std.path == "/" ? "/" : std.path + "/"
        var count = 0
        for url in duplicateIndex.copiesByURL.keys {
            if url.path.hasPrefix(folderPrefix) {
                count += 1
            }
        }
        return count
    }

    func otherDuplicateCopies(for item: FileItem) -> [URL] {
        guard !item.isNavigableFolder else { return [] }
        return duplicateIndex.otherCopies(for: item.url)
    }

    /// Returns duplicated files living inside `folder` together with all their identical twin copies across the Mac.
    func duplicateEntriesInside(folder: FileItem) -> [FolderDuplicateEntry] {
        guard folder.isNavigableFolder else { return [] }
        let std = folder.url.standardizedFileURL
        let prefix = std.path == "/" ? "/" : std.path + "/"

        var entries: [FolderDuplicateEntry] = []
        for (fileURL, group) in duplicateIndex.copiesByURL {
            guard fileURL.path.hasPrefix(prefix) else { continue }
            let others = group.filter { $0 != fileURL }
            guard !others.isEmpty else { continue }
            let size = Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            entries.append(FolderDuplicateEntry(id: fileURL, localFile: fileURL, otherCopies: others, fileSize: size))
        }
        return entries.sorted { $0.fileSize > $1.fileSize }
    }

    func jumpToSearchResult(_ item: FileItem) {
        searchQuery = ""
        recursiveResults = []
        isSearching = false
        cameraMode = .frontalDepth
        if item.isNavigableFolder {
            jumpDirectlyTo(url: item.url)
        } else {
            let parent = item.url.deletingLastPathComponent()
            jumpDirectlyTo(url: parent)
            if let match = currentLayer?.items.first(where: { $0.url.standardizedFileURL == item.url.standardizedFileURL }) {
                selectItem(match)
            } else {
                selectItem(item)
            }
        }
    }

    func jumpToDuplicateCopy(at copyURL: URL) {
        let std = copyURL.standardizedFileURL
        let parent = std.deletingLastPathComponent()
        cameraMode = .frontalDepth
        jumpDirectlyTo(url: parent)
        if let match = currentLayer?.items.first(where: { $0.url.standardizedFileURL == std }) {
            selectItem(match)
        }
    }

    func trashDuplicateCopy(at copyURL: URL) {
        let std = copyURL.standardizedFileURL
        guard let item = service.makeFileItem(from: std) else { return }
        do {
            try service.moveToTrash(item: item)
            removeURLFromDuplicateIndex(std)
            if selectedItem?.url.standardizedFileURL == std {
                selectedItem = nil
                clearPreview()
            }
            reloadCurrentLayer()
            showStatus("Copia enviada a la Papelera: «\(item.name)»")
        } catch {
            handleError(error)
        }
    }

    private func removeURLFromDuplicateIndex(_ removedURL: URL) {
        var nextMap = duplicateIndex.copiesByURL
        if let group = nextMap[removedURL] {
            let remaining = group.filter { $0 != removedURL }
            nextMap.removeValue(forKey: removedURL)
            if remaining.count >= 2 {
                for u in remaining {
                    nextMap[u] = remaining
                }
            } else {
                for u in remaining {
                    nextMap.removeValue(forKey: u)
                }
            }
        }

        // Recalculate groupCount & wastedBytes cleanly
        var seenGroups = Set<[URL]>()
        var wasted: Int64 = 0
        for group in nextMap.values {
            if group.count >= 2 && seenGroups.insert(group).inserted {
                let fileSize = (try? group[0].resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                wasted += Int64(fileSize) * Int64(group.count - 1)
            }
        }
        duplicateIndex = DuplicateIndex(copiesByURL: nextMap, wastedBytes: wasted, groupCount: seenGroups.count)
        duplicateRevision += 1
    }

    // MARK: - Superpower 3: Bolsillo Espacial (Multi-Folder Teleport Tray)

    func addToPocket(_ item: FileItem) {
        let std = item.url.standardizedFileURL
        guard !pocketItems.contains(where: { $0.url.standardizedFileURL == std }) else {
            showStatus("«\(item.name)» ya está en el Bolsillo Espacial")
            return
        }
        pocketItems.append(item)
        isPocketExpanded = true
        showStatus("Añadido al Bolsillo Espacial: «\(item.name)»")
    }

    func removeFromPocket(_ item: FileItem) {
        pocketItems.removeAll { $0.url.standardizedFileURL == item.url.standardizedFileURL }
    }

    func clearPocket() {
        pocketItems.removeAll()
        pocketMapDropMode = .none
    }

    func movePocketItemsHere() {
        movePocketItems(to: currentURL)
    }

    func copyPocketItemsHere() {
        copyPocketItems(to: currentURL)
    }

    func movePocketItems(to destinationURL: URL) {
        guard !pocketItems.isEmpty else { return }
        let dest = destinationURL.standardizedFileURL
        var moved = 0
        var remaining: [FileItem] = []
        for item in pocketItems {
            if item.url.standardizedFileURL == dest || dest.path.hasPrefix(item.url.standardizedFileURL.path + "/") {
                remaining.append(item)
                continue
            }
            do {
                _ = try service.move(item: item, toDirectory: dest)
                moved += 1
            } catch {
                remaining.append(item)
                handleError(error)
            }
        }
        pocketItems = remaining
        if pocketItems.isEmpty { pocketMapDropMode = .none }
        reloadCurrentLayer()
        if cameraMode == .topDownMap {
            prepareTopDownMapBranches()
        }
        if moved > 0 {
            let destName = folderTitle(for: dest)
            showStatus(moved == 1 ? "1 elemento movido a «\(destName)»" : "\(moved) elementos movidos a «\(destName)»")
        }
    }

    func copyPocketItems(to destinationURL: URL) {
        guard !pocketItems.isEmpty else { return }
        let dest = destinationURL.standardizedFileURL
        var copied = 0
        for item in pocketItems {
            do {
                _ = try service.copy(item: item, toDirectory: dest)
                copied += 1
            } catch {
                handleError(error)
            }
        }
        reloadCurrentLayer()
        if cameraMode == .topDownMap {
            prepareTopDownMapBranches()
        }
        if copied > 0 {
            let destName = folderTitle(for: dest)
            showStatus(copied == 1 ? "1 elemento copiado a «\(destName)»" : "\(copied) elementos copiados a «\(destName)»")
        }
    }

    func groupPocketItemsIntoNewFolder(named rawName: String, in destinationURL: URL? = nil) {
        guard !pocketItems.isEmpty else { return }
        let targetParent = (destinationURL ?? currentURL).standardizedFileURL
        do {
            let folderURL = try service.createFolder(in: targetParent, named: rawName)
            var moved = 0
            var remaining: [FileItem] = []
            for item in pocketItems {
                do {
                    _ = try service.move(item: item, toDirectory: folderURL)
                    moved += 1
                } catch {
                    remaining.append(item)
                    handleError(error)
                }
            }
            pocketItems = remaining
            if pocketItems.isEmpty { pocketMapDropMode = .none }
            reloadCurrentLayer()
            if cameraMode == .topDownMap {
                prepareTopDownMapBranches()
            }
            showStatus("Agrupados \(moved) elementos en «\(rawName)»")
        } catch {
            handleError(error)
        }
    }

    // Legacy helper removed — replaced by async multi-level prepareTopDownMapBranches above.

    // MARK: - Selection, Preview & Integrated Editor

    func selectItem(_ item: FileItem?) {
        selectedItem = item
        loadPreview(for: item)
    }

    func loadPreview(for item: FileItem?) {
        clearPreview()
        guard let item else { return }

        switch item.category {
        case .image:
            previewImage = NSImage(contentsOf: item.url)
        case .text, .code:
            do {
                let text = try service.readText(from: item.url)
                editorText = text
                originalEditorText = text
            } catch {
                editorError = error.localizedDescription
            }
        case .folder:
            if item.isNavigableFolder {
                let preview = (try? service.listDirectory(
                    at: item.url,
                    showHidden: showHiddenFiles,
                    sortBy: .name,
                    ascending: true
                )) ?? []
                folderPreviewItems = Array(preview.prefix(40))
            }
        default:
            break
        }
    }

    func saveEditorChanges() {
        guard let item = selectedItem, item.isEditableText else { return }
        do {
            try service.writeText(editorText, to: item.url)
            originalEditorText = editorText
            reloadCurrentLayer()
            showStatus("Guardado «\(item.name)»")
        } catch {
            handleError(error)
        }
    }

    func revertEditorChanges() {
        editorText = originalEditorText
    }

    private func clearPreview() {
        previewImage = nil
        editorText = ""
        originalEditorText = ""
        editorError = nil
        folderPreviewItems = []
    }

    // MARK: - File Operations

    func createFolder(named name: String) {
        do {
            let createdURL = try service.createFolder(in: currentURL, named: name)
            reloadCurrentLayer()
            if let item = currentLayer?.items.first(where: { $0.url == createdURL }) {
                selectItem(item)
            }
            showStatus("Carpeta «\(name)» creada")
        } catch {
            handleError(error)
        }
    }

    func createFile(named name: String) {
        do {
            let createdURL = try service.createFile(in: currentURL, named: name)
            reloadCurrentLayer()
            if let item = currentLayer?.items.first(where: { $0.url == createdURL }) {
                selectItem(item)
            }
            showStatus("Archivo «\(name)» creado")
        } catch {
            handleError(error)
        }
    }

    func renameItem(_ item: FileItem, to newName: String) {
        do {
            let newURL = try service.rename(item: item, to: newName)
            reloadCurrentLayer()
            if let updated = currentLayer?.items.first(where: { $0.url == newURL }) {
                selectItem(updated)
            }
            showStatus("Renombrado a «\(newName)»")
        } catch {
            handleError(error)
        }
    }

    func copyItem(_ item: FileItem) {
        clipboard = .copy(item)
        showStatus("Copiado «\(item.name)»")
    }

    func cutItem(_ item: FileItem) {
        clipboard = .cut(item)
        showStatus("Cortado «\(item.name)» para mover")
    }

    func pasteClipboard() {
        guard let op = clipboard else { return }
        do {
            let newURL: URL
            switch op {
            case .copy(let item):
                newURL = try service.copy(item: item, toDirectory: currentURL)
                showStatus("Pegado «\(newURL.lastPathComponent)»")
            case .cut(let item):
                newURL = try service.move(item: item, toDirectory: currentURL)
                clipboard = nil
                showStatus("Movido «\(newURL.lastPathComponent)»")
            }
            reloadCurrentLayer()
            if let created = currentLayer?.items.first(where: { $0.url == newURL }) {
                selectItem(created)
            }
        } catch {
            handleError(error)
        }
    }

    func moveToTrash(_ item: FileItem) {
        do {
            try service.moveToTrash(item: item)
            if selectedItem?.url == item.url {
                selectedItem = nil
                clearPreview()
            }
            reloadCurrentLayer()
            showStatus("Enviado a la Papelera: «\(item.name)»")
        } catch {
            handleError(error)
        }
    }

    func openDefault(_ item: FileItem) {
        service.openDefault(item: item)
    }

    func revealInFinder(_ item: FileItem) {
        service.revealInFinder(item: item)
    }

    func copyPathToClipboard(_ pathString: String, label: String? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(pathString, forType: .string)
        showStatus("Ruta copiada: \(label ?? pathString)")
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Search

    private func handleSearchChange() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, isRecursiveSearch else {
            recursiveResults = []
            isSearching = false
            return
        }

        isSearching = true
        // When searching from the Topographic Map, search from treeRoot; otherwise from currentURL
        let root = (cameraMode == .topDownMap ? treeRoot.url : currentURL).standardizedFileURL
        let hidden = showHiddenFiles
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000)
            if Task.isCancelled { return }
            let results = await service.searchRecursively(in: root, query: query, showHidden: hidden)
            if !Task.isCancelled {
                self.recursiveResults = results
                self.isSearching = false
            }
        }
    }

    private func clearSelectionAndSearch() {
        selectedItem = nil
        hoveredItem = nil
        closeXRay()
        searchQuery = ""
        recursiveResults = []
        isSearching = false
        clearPreview()
        if spatialLens == .size {
            computeMetricsForActiveLayer()
        }
    }

    // MARK: - Helpers

    private func folderTitle(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }

    private func handleError(_ error: Error) {
        if let fsError = error as? FileSystemError, case .permissionDenied = fsError {
            needsFullDiskAccessHint = true
        }
        errorToast = error.localizedDescription
        scheduleToastDismissal()
    }

    private func showStatus(_ message: String) {
        errorToast = nil
        statusToast = message
        scheduleToastDismissal()
    }

    private func scheduleToastDismissal() {
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                self.statusToast = nil
                self.errorToast = nil
            }
        }
    }
}
