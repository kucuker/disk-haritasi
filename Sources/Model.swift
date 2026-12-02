import Foundation
import SwiftUI

// MARK: - Dosya kategorileri

enum FileCategory: Int, CaseIterable, Identifiable {
    case images, videos, audio, documents, archives, apps, code, other

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .images: return "Görseller"
        case .videos: return "Videolar"
        case .audio: return "Ses"
        case .documents: return "Belgeler"
        case .archives: return "Arşivler"
        case .apps: return "Uygulama & Sistem"
        case .code: return "Kod & Veri"
        case .other: return "Diğer"
        }
    }

    var symbol: String {
        switch self {
        case .images: return "photo"
        case .videos: return "film"
        case .audio: return "music.note"
        case .documents: return "doc.text"
        case .archives: return "archivebox"
        case .apps: return "app.badge"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .other: return "questionmark.folder"
        }
    }

    /// Kategoriler sabit sırada sabit renk alır (renk sıraya göre değil, kategoriye göre).
    var color: Color { Theme.series[rawValue] }

    private static let map: [String: FileCategory] = {
        var m: [String: FileCategory] = [:]
        func add(_ c: FileCategory, _ exts: String) {
            for e in exts.split(separator: " ") { m[String(e)] = c }
        }
        add(.images, "jpg jpeg png gif heic heif tif tiff bmp webp raw cr2 cr3 nef arw dng svg psd ai sketch fig ico icns avif")
        add(.videos, "mp4 mov m4v avi mkv wmv flv webm mpg mpeg 3gp mts m2ts prores")
        add(.audio, "mp3 m4a aac wav flac aiff aif ogg opus wma caf mid midi logicx band")
        add(.documents, "pdf doc docx xls xlsx ppt pptx key pages numbers txt rtf md odt ods odp csv epub tex bib")
        add(.archives, "zip rar 7z tar gz tgz bz2 xz zst dmg iso pkg img sparseimage sparsebundle")
        add(.apps, "app dylib so framework bundle plugin kext a o car nib storyboardc plist strings lproj asar node")
        add(.code, "swift py js ts tsx jsx c h cpp hpp m mm java kt go rs rb php html css scss json xml yaml yml sh sql db sqlite sqlite3 ipynb log lock map wasm pyc class jar whl gem toml ini cfg conf env r jl dart vue svelte")
        // Veri ve yapay zekâ modelleri
        add(.code, "safetensors gguf pt pth ckpt onnx h5 hdf5 npy npz parquet pkl pickle arrow feather mlmodel mlpackage tflite pb tfrecord bin dat idx mat sav")
        add(.archives, "vmdk vdi qcow2 vhd vhdx dsk")
        add(.images, "exr hdr kra xcf")
        add(.documents, "one note rtfd webarchive msg eml mbox vcf ics")
        return m
    }()

    static func classify(_ ext: String) -> FileCategory {
        map[ext.lowercased()] ?? .other
    }

    /// Uzantıdan bulunamazsa konuma göre tahmin eder (uygulama paketleri, sistem, kod klasörleri).
    static func classify(path: String) -> FileCategory {
        let c = classify((path as NSString).pathExtension)
        if c != .other { return c }
        if path.contains(".app/") || path.contains(".framework/") || path.contains(".bundle/")
            || path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.hasPrefix("/Library/Apple/")
            || path.hasPrefix("/private/var/db/") || path.hasPrefix("/Library/Developer/")
            || path.hasPrefix("/opt/homebrew/Cellar/") || path.contains("/Library/Developer/") {
            return .apps
        }
        if path.contains("/node_modules/") || path.contains("/.git/") || path.contains("/site-packages/")
            || path.contains("/.venv/") || path.contains("/__pycache__/") || path.contains("/.cache/huggingface/")
            || path.contains("/.npm/") || path.contains("/Library/Caches/") {
            return .code
        }
        return .other
    }
}

// MARK: - Ağaç

struct FileItem: Identifiable {
    let name: String
    let path: String
    let size: Int64
    var local: Int64 = 0
    let category: FileCategory
    var id: String { path }
}

final class FolderNode: Identifiable, Hashable {
    let name: String
    let url: URL
    weak var parent: FolderNode?
    var children: [FolderNode] = []
    /// 1 MB ve üzeri dosyalar tek tek tutulur; küçükler toplanır.
    var files: [FileItem] = []
    var smallFilesSize: Int64 = 0
    var smallFilesCount: Int = 0
    var size: Int64 = 0
    /// Bu Mac'te gerçekten kapladığı alan (bulut klasörlerinde size'dan küçük olabilir).
    var localSize: Int64 = 0
    var cloudOnlyCount: Int = 0
    var cloudOnlySize: Int64 = 0
    var isCloud = false
    var fileCount: Int = 0
    var folderCount: Int = 0
    var categorySizes = [Int64](repeating: 0, count: FileCategory.allCases.count)
    /// Sıralı içerik listesi önbelleği (ağaç tarama sonrası değişmez; her çizimde yeniden sıralanmaz).
    var cachedEntries: [Entry]?

    init(name: String, url: URL, parent: FolderNode?) {
        self.name = name
        self.url = url
        self.parent = parent
    }

    static func == (a: FolderNode, b: FolderNode) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    var pathChain: [FolderNode] {
        var chain: [FolderNode] = [self]
        var p = parent
        while let n = p { chain.insert(n, at: 0); p = n.parent }
        return chain
    }
}

/// Kopya taraması için düz dosya listesi.
struct ScannedFile {
    let path: String
    let size: Int64
    /// Yalnızca bulutta duran (indirilmemiş) dosya — içeriği asla okunmamalı.
    var dataless = false
}

enum CloudFolders {
    /// ~/Library/CloudStorage/GoogleDrive-* klasörleri
    static var googleDriveRoots: [URL] {
        let base = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/CloudStorage")
        let items = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix("GoogleDrive-") }.sorted { $0.path < $1.path }
    }

    static func driveRoot(containing path: String) -> URL? {
        googleDriveRoots.first { path == $0.path || path.hasPrefix($0.path + "/") }
    }

    static func accountName(_ root: URL) -> String {
        String(root.lastPathComponent.dropFirst("GoogleDrive-".count))
    }

    /// SF_DATALESS: dosyanın içeriği diskte değil, bulutta.
    static func isDataless(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_flags & 0x40000000) != 0
    }
}

// MARK: - Tarayıcı

final class ScanContext {
    var files: [ScannedFile] = []
    var fileCounter = 0
    var byteCounter: Int64 = 0
    var inaccessible = 0
    var cancelled: () -> Bool = { false }
    var onProgress: (Int, Int64, String) -> Void = { _, _, _ in }
    var rootVolume: NSObject?
    var skipPaths: Set<String> = []
    /// Bulut modu: boyut olarak dosyanın gerçek (bulut) boyutu kullanılır.
    var cloudMode = false
    var skippedDrives: [String] = []
    /// Aynı klasör/dosya farklı yollardan (firmlink, /.nofollow, hard link) ikinci kez sayılmasın.
    var seenDirs = Set<UInt64>()
    var seenLinkedFiles = Set<UInt64>()
}

/// Bir yolun (aygıt, inode) kimliği; aynı nesneye giden farklı yolları ayırt eder.
func fileIdentity(_ path: String) -> UInt64? {
    var st = stat()
    guard lstat(path, &st) == 0 else { return nil }
    return (UInt64(UInt32(bitPattern: st.st_dev)) << 40) ^ UInt64(st.st_ino)
}

enum Scanner {
    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
        .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .linkCountKey,
    ]
    static let keySet = Set(keys)
    static let bigFileThreshold: Int64 = 1_048_576

    static func scan(root: URL, ctx: ScanContext) -> FolderNode {
        ctx.rootVolume = (try? root.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        if root.path == "/" {
            // Firmlink'ler yüzünden çift sayımı ve diğer diskleri önle.
            // /.nofollow, /.resolve ve /.vol: macOS'un tüm diski yeniden gösteren özel giriş noktaları
            ctx.skipPaths = ["/System/Volumes", "/Volumes", "/dev", "/private/var/vm", "/.nofollow", "/.resolve", "/.vol"]
        }
        if ctx.cloudMode {
            // Drive kök dizinindeki gizli önbellek/geçici klasörleri atla (.tmp, .Encrypted, .Trash…)
            let items = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            for i in items where i.hasPrefix(".") { ctx.skipPaths.insert(root.appendingPathComponent(i).path) }
        } else if CloudFolders.driveRoot(containing: root.path) == nil {
            // Google Drive normal taramada ayrı tutulur
            for d in CloudFolders.googleDriveRoots {
                ctx.skipPaths.insert(d.path)
                if d.path.hasPrefix(root.path + "/") || root.path == "/" { ctx.skippedDrives.append(d.path) }
            }
        }
        let isDriveAccount = CloudFolders.googleDriveRoots.contains { $0.path == root.path }
        let name = root.path == "/" ? "Macintosh HD" : (isDriveAccount ? "Google Drive" : FileManager.default.displayName(atPath: root.path))
        return scanDir(root, name: name, parent: nil, ctx: ctx) ?? FolderNode(name: name, url: root, parent: nil)
    }

    /// nil: bu klasör başka bir yoldan zaten sayıldı (listeye hiç eklenmez).
    private static func scanDir(_ url: URL, name: String, parent: FolderNode?, ctx: ScanContext) -> FolderNode? {
        if let id = fileIdentity(url.path), !ctx.seenDirs.insert(id).inserted {
            return nil
        }
        let node = FolderNode(name: name, url: url, parent: parent)
        node.isCloud = ctx.cloudMode
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: []) else {
            ctx.inaccessible += 1
            return node
        }
        for item in items {
            if ctx.cancelled() { break }
            guard let rv = try? item.resourceValues(forKeys: keySet) else { continue }
            if rv.isSymbolicLink == true { continue }

            if rv.isDirectory == true {
                var ipath = item.path
                if ipath.count > 1 && ipath.hasSuffix("/") { ipath.removeLast() }
                if ctx.skipPaths.contains(ipath) { continue }
                if let vol = (try? item.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject,
                   let rootVol = ctx.rootVolume, !vol.isEqual(rootVol) {
                    continue // başka disk / bağlama noktası
                }
                guard let child = scanDir(item, name: item.lastPathComponent, parent: node, ctx: ctx) else { continue }
                node.children.append(child)
                node.size += child.size
                node.localSize += child.localSize
                node.cloudOnlyCount += child.cloudOnlyCount
                node.cloudOnlySize += child.cloudOnlySize
                node.fileCount += child.fileCount
                node.folderCount += child.folderCount + 1
                for i in 0..<node.categorySizes.count { node.categorySizes[i] += child.categorySizes[i] }
            } else if rv.isRegularFile == true {
                if let links = rv.linkCount, links > 1, let id = fileIdentity(item.path),
                   !ctx.seenLinkedFiles.insert(id).inserted {
                    continue // hard link: aynı dosya zaten sayıldı
                }
                let logical = Int64(rv.fileSize ?? 0)
                let onDisk = Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? rv.fileSize ?? 0)
                let cat = FileCategory.classify(path: item.path)
                let dataless = onDisk < logical && CloudFolders.isDataless(item.path)
                let size = ctx.cloudMode ? logical : onDisk
                node.size += size
                node.localSize += onDisk
                if dataless { node.cloudOnlyCount += 1; node.cloudOnlySize += logical }
                node.fileCount += 1
                node.categorySizes[cat.rawValue] += size
                if size >= bigFileThreshold {
                    node.files.append(FileItem(name: item.lastPathComponent, path: item.path, size: size, local: onDisk, category: cat))
                } else {
                    node.smallFilesSize += size
                    node.smallFilesCount += 1
                }
                if logical > 0 { ctx.files.append(ScannedFile(path: item.path, size: logical, dataless: dataless)) }
                ctx.fileCounter += 1
                ctx.byteCounter += onDisk
                if ctx.fileCounter % 1500 == 0 {
                    ctx.onProgress(ctx.fileCounter, ctx.byteCounter, url.path)
                }
            }
        }
        node.children.sort { $0.size > $1.size }
        node.files.sort { $0.size > $1.size }
        return node
    }
}

// MARK: - Biçimlendirme

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        if b == 0 { return "0 KB" }
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        return f.string(fromByteCount: b)
    }

    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "tr_TR")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func percent(_ part: Int64, of total: Int64) -> String {
        guard total > 0 else { return "0%" }
        let p = Double(part) / Double(total) * 100
        if p < 0.1 && p > 0 { return "<0,1%" }
        return String(format: "%%%.1f", p).replacingOccurrences(of: ".", with: ",")
    }

    static func date(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }

    static func shortPath(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}


/// Dosya türleri ekranının verisi: tür başına dosya sayısı ve en büyük 50 dosya.
struct TypeIndex {
    var counts: [Int]
    var top: [[ScannedFile]]

    static func build(_ files: [ScannedFile]) -> TypeIndex {
        let n = FileCategory.allCases.count
        var counts = Array(repeating: 0, count: n)
        var buckets = Array(repeating: [ScannedFile](), count: n)
        for f in files {
            let c = FileCategory.classify(path: f.path).rawValue
            counts[c] += 1
            buckets[c].append(f)
        }
        let top = buckets.map { Array($0.sorted { $0.size > $1.size }.prefix(50)) }
        return TypeIndex(counts: counts, top: top)
    }
}
