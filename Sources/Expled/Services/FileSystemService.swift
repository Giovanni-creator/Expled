import AppKit
import CryptoKit
import Foundation
import QuickLookThumbnailing

enum FileSystemError: LocalizedError {
    case permissionDenied(URL)
    case invalidName
    case alreadyExists(String)
    case fileTooLargeToEdit(Int64)
    case unreadableText
    case underlying(Error)

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let url):
            return "macOS bloqueó el acceso a «\(url.lastPathComponent)». Otorga Acceso total al disco a Expled en Ajustes del Sistema."
        case .invalidName:
            return "El nombre no puede estar vacío ni contener barras (/)."
        case .alreadyExists(let name):
            return "Ya existe un elemento llamado «\(name)» en esta carpeta."
        case .fileTooLargeToEdit(let size):
            let formatted = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            return "El archivo pesa \(formatted). Para mantener la fluidez, el editor integrado admite hasta 2 MB."
        case .unreadableText:
            return "No se pudo decodificar el archivo como texto legible."
        case .underlying(let error):
            return error.localizedDescription
        }
    }
}

final class FileSystemService {
    static let shared = FileSystemService()
    private let fm = FileManager.default

    private let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isPackageKey,
        .isHiddenKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    func listDirectory(
        at url: URL,
        showHidden: Bool,
        sortBy: SortOption,
        ascending: Bool
    ) throws -> [FileItem] {
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: resourceKeys,
                options: options
            )
        } catch let error as NSError {
            if isPermissionError(error) {
                throw FileSystemError.permissionDenied(url)
            }
            throw FileSystemError.underlying(error)
        }

        let items = contents.compactMap { makeFileItem(from: $0, computeChildCount: false) }
        return sortItems(items, by: sortBy, ascending: ascending)
    }

    func listSubdirectories(at url: URL, showHidden: Bool) -> [URL] {
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        guard let contents = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: options
        ) else {
            return []
        }

        let skipNoise: Set<String> = ["node_modules", ".git", ".build", "DerivedData", "Caches", ".Trash"]
        let folders = contents.filter { child in
            let name = child.lastPathComponent
            if !showHidden && skipNoise.contains(name) { return false }
            let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return (vals?.isDirectory ?? false) && !(vals?.isPackage ?? false)
        }
        return folders.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    /// Background fair level-by-level BFS discovery of directory branches up to `maxDepth` & `maxNodes`
    /// so ALL sibling branches expand evenly instead of one large branch starving the rest.
    func discoverDirectoryTree(
        rootURL: URL,
        maxDepth: Int,
        showHidden: Bool,
        maxNodes: Int = 500
    ) async -> [URL: [URL]] {
        let standardizedRoot = rootURL.standardizedFileURL
        return await Task.detached(priority: .userInitiated) {
            let localFM = FileManager.default
            let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
            let skipNoise: Set<String> = [
                "node_modules", ".git", ".build", "DerivedData", "Caches", ".Trash",
                "Library", "System", "private", "dev", "cores", "opt", "usr", "sbin", "bin"
            ]
            var result: [URL: [URL]] = [:]
            var currentLevel: [URL] = [standardizedRoot]
            var totalDiscovered = 1

            for depth in 0..<maxDepth {
                if Task.isCancelled || currentLevel.isEmpty || totalDiscovered >= maxNodes { break }
                var nextLevel: [URL] = []

                // Compute fair per-parent child cap for this level so every sibling branch gets visibility
                let remaining = max(0, maxNodes - totalDiscovered)
                let perParentCap: Int
                if depth == 0 {
                    perParentCap = 32
                } else {
                    perParentCap = max(4, min(14, remaining / max(1, currentLevel.count) + 2))
                }

                for current in currentLevel {
                    if Task.isCancelled || totalDiscovered >= maxNodes { break }
                    guard let contents = try? localFM.contentsOfDirectory(
                        at: current,
                        includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                        options: options
                    ) else {
                        result[current] = []
                        continue
                    }

                    let subdirs = contents.compactMap { child -> URL? in
                        let std = child.standardizedFileURL
                        let name = std.lastPathComponent
                        if !showHidden && skipNoise.contains(name) { return nil }
                        let vals = try? std.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                        guard (vals?.isDirectory ?? false), !(vals?.isPackage ?? false) else { return nil }
                        return std
                    }.sorted {
                        $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                    }

                    let budgetLeft = max(0, maxNodes - totalDiscovered)
                    let capped = Array(subdirs.prefix(min(perParentCap, budgetLeft)))
                    result[current] = capped
                    totalDiscovered += capped.count
                    nextLevel.append(contentsOf: capped)
                }

                currentLevel = nextLevel
            }
            return result
        }.value
    }

    func makeFileItem(from url: URL, computeChildCount: Bool = false) -> FileItem? {
        let values = try? url.resourceValues(forKeys: Set(resourceKeys))
        let isDir = values?.isDirectory ?? false
        let isPackage = values?.isPackage ?? false
        let isHidden = values?.isHidden ?? url.lastPathComponent.hasPrefix(".")
        let isSymlink = values?.isSymbolicLink ?? false
        let size = Int64(values?.fileSize ?? 0)
        let modDate = values?.contentModificationDate
        let ext = url.pathExtension
        let category = FileItem.classify(extension: ext, isDirectory: isDir, isPackage: isPackage)

        var childCount: Int? = nil
        if computeChildCount && isDir && !isPackage {
            if let children = try? fm.contentsOfDirectory(atPath: url.path) {
                childCount = children.filter { !$0.hasPrefix(".") }.count
            }
        }

        return FileItem(
            id: url,
            url: url,
            name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
            isDirectory: isDir,
            isPackage: isPackage,
            isHidden: isHidden,
            isSymbolicLink: isSymlink,
            size: size,
            modifiedDate: modDate,
            fileExtension: ext,
            category: category,
            childCount: childCount
        )
    }

    func sortItems(_ items: [FileItem], by option: SortOption, ascending: Bool) -> [FileItem] {
        items.sorted { lhs, rhs in
            // Folders always stay grouped before files for clearer 3D spatial hierarchy
            if lhs.isNavigableFolder != rhs.isNavigableFolder {
                return lhs.isNavigableFolder
            }

            let comparison: ComparisonResult
            switch option {
            case .name:
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .date:
                let lDate = lhs.modifiedDate ?? .distantPast
                let rDate = rhs.modifiedDate ?? .distantPast
                comparison = lDate.compare(rDate)
            case .size:
                if lhs.size == rhs.size {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = lhs.size < rhs.size ? .orderedAscending : .orderedDescending
                }
            case .kind:
                let catCompare = lhs.category.displayName.localizedStandardCompare(rhs.category.displayName)
                comparison = catCompare == .orderedSame
                    ? lhs.name.localizedStandardCompare(rhs.name)
                    : catCompare
            }

            return ascending ? (comparison == .orderedAscending) : (comparison == .orderedDescending)
        }
    }

    func searchRecursively(
        in rootURL: URL,
        query: String,
        showHidden: Bool,
        maxResults: Int = 200
    ) async -> [FileItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return [] }

        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return [] }
            let options: FileManager.DirectoryEnumerationOptions = showHidden
                ? [.skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants]

            guard let enumerator = FileManager.default.enumerator(
                at: rootURL,
                includingPropertiesForKeys: self.resourceKeys,
                options: options,
                errorHandler: { _, _ in true }
            ) else {
                return []
            }

            var results: [FileItem] = []
            var visited = 0
            let maxVisited = 25_000

            while let next = enumerator.nextObject() as? URL {
                if Task.isCancelled { break }
                visited += 1
                if visited > maxVisited || results.count >= maxResults { break }

                let name = next.lastPathComponent
                if name == ".git" || name == "node_modules" || name == ".build" {
                    enumerator.skipDescendants()
                    continue
                }

                if name.lowercased().contains(trimmed) {
                    if let item = self.makeFileItem(from: next, computeChildCount: false) {
                        results.append(item)
                    }
                }
            }
            return results
        }.value
    }

    func createFolder(in directory: URL, named rawName: String) throws -> URL {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else {
            throw FileSystemError.invalidName
        }
        let target = directory.appendingPathComponent(name, isDirectory: true)
        if fm.fileExists(atPath: target.path) {
            throw FileSystemError.alreadyExists(name)
        }
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: false)
            return target
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(directory) }
            throw FileSystemError.underlying(error)
        }
    }

    func createFile(in directory: URL, named rawName: String, content: String = "") throws -> URL {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else {
            throw FileSystemError.invalidName
        }
        let target = directory.appendingPathComponent(name, isDirectory: false)
        if fm.fileExists(atPath: target.path) {
            throw FileSystemError.alreadyExists(name)
        }
        do {
            try content.write(to: target, atomically: true, encoding: .utf8)
            return target
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(directory) }
            throw FileSystemError.underlying(error)
        }
    }

    func rename(item: FileItem, to rawNewName: String) throws -> URL {
        let newName = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, !newName.contains("/") else {
            throw FileSystemError.invalidName
        }
        let destination = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        if destination == item.url { return destination }
        if fm.fileExists(atPath: destination.path) {
            throw FileSystemError.alreadyExists(newName)
        }
        do {
            try fm.moveItem(at: item.url, to: destination)
            return destination
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(item.url) }
            throw FileSystemError.underlying(error)
        }
    }

    func copy(item: FileItem, toDirectory directory: URL) throws -> URL {
        let destination = uniqueDestinationURL(for: item.url.lastPathComponent, in: directory)
        do {
            try fm.copyItem(at: item.url, to: destination)
            return destination
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(directory) }
            throw FileSystemError.underlying(error)
        }
    }

    func move(item: FileItem, toDirectory directory: URL) throws -> URL {
        let destination = uniqueDestinationURL(for: item.url.lastPathComponent, in: directory)
        if destination == item.url { return destination }
        do {
            try fm.moveItem(at: item.url, to: destination)
            return destination
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(directory) }
            throw FileSystemError.underlying(error)
        }
    }

    func moveToTrash(item: FileItem) throws {
        do {
            var resultingURL: NSURL?
            try fm.trashItem(at: item.url, resultingItemURL: &resultingURL)
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(item.url) }
            throw FileSystemError.underlying(error)
        }
    }

    func readText(from url: URL) throws -> String {
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if size > 2 * 1024 * 1024 {
            throw FileSystemError.fileTooLargeToEdit(size)
        }
        let data = try Data(contentsOf: url)
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        throw FileSystemError.unreadableText
    }

    func writeText(_ text: String, to url: URL) throws {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch let error as NSError {
            if isPermissionError(error) { throw FileSystemError.permissionDenied(url) }
            throw FileSystemError.underlying(error)
        }
    }

    func openDefault(item: FileItem) {
        NSWorkspace.shared.open(item.url)
    }

    func revealInFinder(item: FileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func mountedVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsBrowsableKey]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls
    }

    /// Computes bounded folder footprint & latest activity date asynchronously
    /// so Size Lens & Topographic 3D Map stay responsive even on large macOS folders.
    func computeFolderMetrics(at url: URL, maxEntries: Int = 2500) async -> FolderMetrics {
        let standardized = url.standardizedFileURL
        return await Task.detached(priority: .utility) {
            let localFM = FileManager.default
            var totalBytes: Int64 = 0
            var latestDate: Date? = (try? standardized.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            var count = 0

            guard let enumerator = localFM.enumerator(
                at: standardized,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else {
                return FolderMetrics(totalSize: 0, latestModified: latestDate, itemCount: 0)
            }

            var scanned = 0
            while let next = enumerator.nextObject() as? URL {
                if Task.isCancelled { break }
                scanned += 1
                if scanned > maxEntries { break }

                let name = next.lastPathComponent
                if name == ".git" || name == "node_modules" || name == ".build" {
                    enumerator.skipDescendants()
                    continue
                }

                if let vals = try? next.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]) {
                    if vals.isDirectory != true {
                        totalBytes += Int64(vals.fileSize ?? 0)
                    }
                    if let mod = vals.contentModificationDate {
                        if let currentLatest = latestDate {
                            if mod > currentLatest { latestDate = mod }
                        } else {
                            latestDate = mod
                        }
                    }
                    count += 1
                }
            }

            return FolderMetrics(totalSize: totalBytes, latestModified: latestDate, itemCount: count)
        }.value
    }

    /// Fast 3-stage duplicate file detector (exact size -> partial 32KB hash -> full streamed SHA-256).
    /// Finds exact identical copies even if renamed or stored in other branches, with zero false positives.
    func scanDuplicates(
        in rootURL: URL,
        showHidden: Bool,
        maxFiles: Int = 18_000
    ) async -> DuplicateIndex {
        let standardizedRoot = rootURL.standardizedFileURL
        return await Task.detached(priority: .utility) {
            let localFM = FileManager.default
            let options: FileManager.DirectoryEnumerationOptions = showHidden
                ? [.skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants]
            let skipNoise: Set<String> = [
                "node_modules", ".git", ".build", "DerivedData", "Caches", ".Trash",
                "Library", "System", "private", "dev", "cores", "opt", "usr", "sbin", "bin"
            ]

            // Stage 1: Group non-empty regular files by exact byte size
            var bySize: [Int64: [URL]] = [:]
            var visited = 0

            guard let enumerator = localFM.enumerator(
                at: standardizedRoot,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
                options: options,
                errorHandler: { _, _ in true }
            ) else {
                return .empty
            }

            while let next = enumerator.nextObject() as? URL {
                if Task.isCancelled { return .empty }
                let name = next.lastPathComponent
                if !showHidden && skipNoise.contains(name) {
                    enumerator.skipDescendants()
                    continue
                }

                guard let vals = try? next.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                      vals.isRegularFile == true,
                      vals.isSymbolicLink != true,
                      let size = vals.fileSize,
                      size > 0 else {
                    continue
                }

                visited += 1
                if visited > maxFiles { break }
                bySize[Int64(size), default: []].append(next.standardizedFileURL)
            }

            // Stage 2: Partial hash (first 16KB + last 16KB) only for files sharing an exact size
            var partialBuckets: [String: (size: Int64, urls: [URL])] = [:]
            for (size, urls) in bySize where urls.count >= 2 {
                if Task.isCancelled { return .empty }
                for url in urls {
                    if let pHash = Self.partialHash(url: url, fileSize: size) {
                        let key = "\(size):\(pHash)"
                        var entry = partialBuckets[key] ?? (size: size, urls: [])
                        entry.urls.append(url)
                        partialBuckets[key] = entry
                    }
                }
            }

            // Stage 3: Full streamed SHA-256 verification for zero false positives
            var fullBuckets: [String: (size: Int64, urls: [URL])] = [:]
            for (_, candidate) in partialBuckets where candidate.urls.count >= 2 {
                if Task.isCancelled { return .empty }
                for url in candidate.urls {
                    if let fHash = Self.fullStreamedSHA256(url: url) {
                        var entry = fullBuckets[fHash] ?? (size: candidate.size, urls: [])
                        entry.urls.append(url)
                        fullBuckets[fHash] = entry
                    }
                }
            }

            var copiesByURL: [URL: [URL]] = [:]
            var wastedBytes: Int64 = 0
            var groupCount = 0

            for (_, group) in fullBuckets where group.urls.count >= 2 {
                let sorted = group.urls.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                groupCount += 1
                wastedBytes += group.size * Int64(sorted.count - 1)
                for url in sorted {
                    copiesByURL[url] = sorted
                }
            }

            return DuplicateIndex(copiesByURL: copiesByURL, wastedBytes: wastedBytes, groupCount: groupCount)
        }.value
    }

    private static func partialHash(url: URL, fileSize: Int64) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunk = 16_384
        if let head = try? handle.read(upToCount: chunk) {
            hasher.update(data: head)
        }
        if fileSize > Int64(chunk) {
            let offset = UInt64(max(0, fileSize - Int64(chunk)))
            if (try? handle.seek(toOffset: offset)) != nil,
               let tail = try? handle.read(upToCount: chunk) {
                hasher.update(data: tail)
            }
        }
        return hasher.finalize().compactMap { String(format: "%02x", $0) }.joined()
    }

    private static func fullStreamedSHA256(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let bufferSize = 262_144 // 256 KB streaming chunks -> low memory even on multi-GB files
        while true {
            guard let data = try? handle.read(upToCount: bufferSize), !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().compactMap { String(format: "%02x", $0) }.joined()
    }

    private func uniqueDestinationURL(for filename: String, in directory: URL) -> URL {
        let candidate = directory.appendingPathComponent(filename)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let ext = candidate.pathExtension
        let base = candidate.deletingPathExtension().lastPathComponent
        var index = 1
        while true {
            let suffix = index == 1 ? " copia" : " copia \(index)"
            let nextName = ext.isEmpty ? "\(base)\(suffix)" : "\(base)\(suffix).\(ext)"
            let nextURL = directory.appendingPathComponent(nextName)
            if !fm.fileExists(atPath: nextURL.path) {
                return nextURL
            }
            index += 1
        }
    }

    private func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError) {
            return true
        }
        if error.domain == NSPOSIXErrorDomain &&
            (error.code == Int(EACCES) || error.code == Int(EPERM)) {
            return true
        }
        return false
    }
}

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    init() {
        cache.countLimit = 400
    }

    func cachedOrSystemIcon(for url: URL) -> NSImage {
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func loadThumbnail(for url: URL, size: CGSize = CGSize(width: 256, height: 256), completion: @escaping (NSImage) -> Void) {
        if let cached = cache.object(forKey: url as NSURL) {
            completion(cached)
            return
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )

        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
            Task { @MainActor in
                self?.cache.setObject(image, forKey: url as NSURL)
                completion(image)
            }
        }
    }
}
