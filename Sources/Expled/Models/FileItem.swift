import AppKit
import Foundation
import SwiftUI

enum FileCategory: String, CaseIterable {
    case folder
    case image
    case pdf
    case code
    case text
    case audio
    case video
    case archive
    case app
    case other

    var displayName: String {
        switch self {
        case .folder: return "Carpeta"
        case .image: return "Imagen"
        case .pdf: return "Documento PDF"
        case .code: return "Código"
        case .text: return "Texto"
        case .audio: return "Audio"
        case .video: return "Video"
        case .archive: return "Archivo comprimido"
        case .app: return "Aplicación"
        case .other: return "Archivo"
        }
    }

    var symbolName: String {
        switch self {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .pdf: return "doc.richtext.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .text: return "doc.text.fill"
        case .audio: return "waveform"
        case .video: return "film.fill"
        case .archive: return "archivebox.fill"
        case .app: return "app.badge.fill"
        case .other: return "doc.fill"
        }
    }

    var accentNSColor: NSColor {
        switch self {
        case .folder: return NSColor(calibratedRed: 0.47, green: 0.57, blue: 0.68, alpha: 1.0)
        case .image: return NSColor(calibratedRed: 0.66, green: 0.51, blue: 0.55, alpha: 1.0)
        case .pdf: return NSColor(calibratedRed: 0.68, green: 0.47, blue: 0.45, alpha: 1.0)
        case .code: return NSColor(calibratedRed: 0.46, green: 0.62, blue: 0.55, alpha: 1.0)
        case .text: return NSColor(calibratedRed: 0.58, green: 0.62, blue: 0.68, alpha: 1.0)
        case .audio: return NSColor(calibratedRed: 0.57, green: 0.51, blue: 0.64, alpha: 1.0)
        case .video: return NSColor(calibratedRed: 0.68, green: 0.56, blue: 0.44, alpha: 1.0)
        case .archive: return NSColor(calibratedRed: 0.64, green: 0.58, blue: 0.45, alpha: 1.0)
        case .app: return NSColor(calibratedRed: 0.51, green: 0.55, blue: 0.67, alpha: 1.0)
        case .other: return NSColor(calibratedRed: 0.52, green: 0.54, blue: 0.58, alpha: 1.0)
        }
    }

    var accentColor: Color {
        Color(nsColor: accentNSColor)
    }
}

struct FileItem: Identifiable, Hashable {
    let id: URL
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymbolicLink: Bool
    let size: Int64
    let modifiedDate: Date?
    let fileExtension: String
    let category: FileCategory
    let childCount: Int?

    var isNavigableFolder: Bool {
        isDirectory && !isPackage
    }

    var isEditableText: Bool {
        category == .text || category == .code
    }

    var formattedSize: String {
        if isNavigableFolder {
            if let count = childCount {
                return count == 1 ? "1 elemento" : "\(count) elementos"
            }
            return "Carpeta"
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String {
        guard let date = modifiedDate else { return "—" }
        return FileItem.dateFormatter.string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "es_ES")
        return formatter
    }()

    static func classify(extension ext: String, isDirectory: Bool, isPackage: Bool) -> FileCategory {
        let lower = ext.lowercased()
        if lower == "app" {
            return .app
        }
        if isDirectory && !isPackage {
            return .folder
        }
        switch lower {
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "svg", "ico", "icns":
            return .image
        case "pdf":
            return .pdf
        case "swift", "rs", "ts", "tsx", "js", "jsx", "py", "rb", "go", "java", "kt", "c", "h", "cpp", "hpp",
             "m", "mm", "cs", "php", "html", "css", "scss", "json", "yaml", "yml", "toml", "xml", "sh", "zsh",
             "bash", "sql", "dockerfile", "makefile", "gradle", "plist":
            return .code
        case "txt", "md", "markdown", "rtf", "csv", "log", "ini", "conf", "env", "gitignore", "license":
            return .text
        case "mp3", "wav", "m4a", "flac", "aac", "ogg", "aiff":
            return .audio
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            return .video
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg":
            return .archive
        default:
            return .other
        }
    }
}

enum SortOption: String, CaseIterable, Identifiable {
    case name = "Nombre"
    case date = "Fecha"
    case size = "Tamaño"
    case kind = "Tipo"

    var id: String { rawValue }
}

enum ClipboardOperation {
    case copy(FileItem)
    case cut(FileItem)

    var item: FileItem {
        switch self {
        case .copy(let item), .cut(let item):
            return item
        }
    }

    var isCut: Bool {
        if case .cut = self { return true }
        return false
    }
}

struct DepthLayer: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let title: String
    var items: [FileItem]
    let depthIndex: Int

    static func == (lhs: DepthLayer, rhs: DepthLayer) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url && lhs.items == rhs.items && lhs.depthIndex == rhs.depthIndex
    }
}

enum SpatialLens: String, CaseIterable, Identifiable {
    case normal = "Normal"
    case recency = "Tiempo"
    case size = "Peso"
    case clusters = "Islas"
    case duplicates = "Duplicados"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .normal: return "square.grid.2x2"
        case .recency: return "clock.arrow.circlepath"
        case .size: return "cube.fill"
        case .clusters: return "rectangle.3.group"
        case .duplicates: return "doc.on.doc.fill"
        }
    }
}

struct DuplicateIndex: Equatable {
    /// Maps each standardized file URL to ALL identical copy URLs (including itself, count >= 2)
    let copiesByURL: [URL: [URL]]
    /// Total redundant bytes recoverable if keeping 1 copy of each group
    let wastedBytes: Int64
    /// Total number of duplicate groups found
    let groupCount: Int

    static let empty = DuplicateIndex(copiesByURL: [:], wastedBytes: 0, groupCount: 0)

    var formattedWastedSpace: String {
        ByteCountFormatter.string(fromByteCount: wastedBytes, countStyle: .file)
    }

    func copies(for url: URL) -> [URL] {
        copiesByURL[url.standardizedFileURL] ?? []
    }

    func otherCopies(for url: URL) -> [URL] {
        let std = url.standardizedFileURL
        return (copiesByURL[std] ?? []).filter { $0 != std }
    }
}

enum TopographyMetric: String, CaseIterable, Identifiable {
    case activity = "Actividad"
    case size = "Peso"
    case duplicates = "Duplicados"

    var id: String { rawValue }
}

struct FolderDuplicateEntry: Identifiable, Equatable {
    let id: URL
    let localFile: URL
    let otherCopies: [URL]
    let fileSize: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

struct FolderMetrics: Equatable {
    let totalSize: Int64
    let latestModified: Date?
    let itemCount: Int

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    }

    var recencyScore: Double {
        guard let date = latestModified else { return 0.08 }
        let ageHours = max(0, Date().timeIntervalSince(date) / 3600.0)
        if ageHours <= 24 { return 1.0 }
        if ageHours <= 24 * 7 { return 0.76 }
        if ageHours <= 24 * 30 { return 0.48 }
        if ageHours <= 24 * 180 { return 0.25 }
        return 0.10
    }

    var recencyTag: String {
        guard let date = latestModified else { return "Sin fecha" }
        let ageHours = max(0, Date().timeIntervalSince(date) / 3600.0)
        if ageHours <= 24 { return "Hoy" }
        if ageHours <= 24 * 7 { return "7 días" }
        if ageHours <= 24 * 30 { return "30 días" }
        return "Archivo"
    }
}

extension FileItem {
    var recencyBucket: Int {
        guard let date = modifiedDate else { return 3 }
        let ageHours = max(0, Date().timeIntervalSince(date) / 3600.0)
        if ageHours <= 24 { return 0 }       // Hoy
        if ageHours <= 24 * 7 { return 1 }   // Esta semana
        if ageHours <= 24 * 30 { return 2 }  // Este mes
        return 3                              // Archivo
    }

    var recencyLabel: String {
        switch recencyBucket {
        case 0: return "HOY"
        case 1: return "7D"
        case 2: return "30D"
        default: return "ANTIGUO"
        }
    }

    var clusterGroupTitle: String {
        switch category {
        case .folder: return "Carpetas"
        case .image: return "Imágenes"
        case .pdf, .text: return "Documentos"
        case .code: return "Código"
        case .audio, .video: return "Multimedia"
        case .archive, .app, .other: return "Otros"
        }
    }
}

