import Foundation
import CryptoKit

struct DupFile: Identifiable, Hashable, Codable {
    let path: String
    let modified: Date?
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var folder: String { (path as NSString).deletingLastPathComponent }
}

struct DuplicateGroup: Identifiable, Codable {
    var id = UUID()
    let size: Int64
    var files: [DupFile]
    var name: String { files.first?.name ?? "" }
    var wasted: Int64 { size * Int64(max(files.count - 1, 0)) }
    var category: FileCategory { FileCategory.classify((name as NSString).pathExtension) }
}

/// Üç aşamalı kopya tespiti: boyut → kısmi özet (baş+son) → tam SHA-256.
/// Böylece yalnızca gerçekten aynı içeriğe sahip dosyalar eşleşir.
enum DuplicateFinder {
    static let edge = 16 * 1024

    /// Uygulama paketlerinin, sistemin ve proje bağımlılıklarının içindeki kopyalar listelenmez:
    /// bunlar silinirse uygulama/proje bozulur, ayrıca listeyi yüz binlerce gruba şişirip programı yavaşlatırlar.
    static let protectedPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/", "/private/", "/Library/Apple/", "/opt/", "/Library/Developer/"]
    static let protectedParts = [".app/", ".framework/", ".bundle/", ".xpc/", ".appex/", ".plugin/", ".kext/",
                                 "/node_modules/", "/.git/", "/site-packages/"]
    static func isProtected(_ p: String) -> Bool {
        for x in protectedPrefixes where p.hasPrefix(x) { return true }
        for x in protectedParts where p.contains(x) { return true }
        return false
    }

    static func find(
        files: [ScannedFile],
        minSize: Int64,
        cancelled: () -> Bool,
        progress: (String, Double) -> Void
    ) -> [DuplicateGroup] {
        // 1) Boyuta göre grupla
        progress("Boyuta göre gruplanıyor…", 0)
        var bySize: [Int64: [String]] = [:]
        // Yalnızca bulutta duran dosyalar okunmaz (okumak indirmeyi tetikler).
        for f in files where f.size >= minSize && !f.dataless && !isProtected(f.path) {
            bySize[f.size, default: []].append(f.path)
        }
        let sizeGroups = bySize.filter { $0.value.count > 1 }
        let totalCandidates = sizeGroups.values.reduce(0) { $0 + $1.count }
        guard totalCandidates > 0 else { return [] }

        // Aynı inode'a (hard link) işaret eden yolları tek say.
        func uniqueByInode(_ paths: [String]) -> [String] {
            var seen = Set<String>()
            var out: [String] = []
            for p in paths {
                if let a = try? FileManager.default.attributesOfItem(atPath: p),
                   let ino = a[.systemFileNumber] as? NSNumber, let dev = a[.systemNumber] as? NSNumber {
                    let key = "\(dev)-\(ino)"
                    if seen.insert(key).inserted { out.append(p) }
                } else {
                    out.append(p)
                }
            }
            return out
        }

        // 2) Kısmi özet
        var partialGroups: [(Int64, [String])] = []
        var done = 0
        for (size, paths) in sizeGroups {
            if cancelled() { return [] }
            let uniq = uniqueByInode(paths)
            if uniq.count < 2 { done += paths.count; continue }
            var byHash: [String: [String]] = [:]
            for p in uniq {
                if let h = partialHash(path: p, size: size) { byHash[h, default: []].append(p) }
                done += 1
                if done % 50 == 0 {
                    progress("Hızlı karşılaştırma: \(Fmt.count(done)) / \(Fmt.count(totalCandidates)) dosya", Double(done) / Double(totalCandidates) * 0.4)
                }
            }
            for g in byHash.values where g.count > 1 { partialGroups.append((size, g)) }
        }

        // 3) Tam özet (yalnızca kısmi özeti 32 KB'den büyük olanlar için gerekli)
        let fullBytes = partialGroups.reduce(Int64(0)) { $0 + ($1.0 > Int64(edge * 2) ? $1.0 * Int64($1.1.count) : 0) }
        var hashedBytes: Int64 = 0
        var result: [DuplicateGroup] = []
        for (size, paths) in partialGroups {
            if cancelled() { return [] }
            var groups: [[String]]
            if size <= Int64(edge * 2) {
                groups = [paths] // kısmi özet tüm dosyayı kapsadı
            } else {
                var byHash: [String: [String]] = [:]
                for p in paths {
                    if cancelled() { return [] }
                    if let h = fullHash(path: p) { byHash[h, default: []].append(p) }
                    hashedBytes += size
                    let frac = fullBytes > 0 ? Double(hashedBytes) / Double(fullBytes) : 1
                    progress("İçerik doğrulanıyor: \(Fmt.bytes(hashedBytes)) / \(Fmt.bytes(fullBytes))", 0.4 + frac * 0.6)
                }
                groups = byHash.values.filter { $0.count > 1 }
            }
            for g in groups {
                let dfs = g.map { p -> DupFile in
                    let mod = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date
                    return DupFile(path: p, modified: mod)
                }.sorted { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
                result.append(DuplicateGroup(size: size, files: dfs))
            }
        }
        progress("Tamamlandı", 1)
        return result.sorted { $0.wasted > $1.wasted }
    }

    /// İndirme yapmadan olası kopyalar: normalleştirilmiş ad + birebir aynı boyut.
    /// "rapor (1).pdf", "rapor - Kopya.pdf", "Copy of rapor.pdf" → "rapor.pdf"
    static func findByName(files: [ScannedFile], minSize: Int64) -> [DuplicateGroup] {
        var groups: [String: [String]] = [:]
        for f in files where f.size >= minSize {
            let key = "\(f.size)|\(normalizedName((f.path as NSString).lastPathComponent))"
            groups[key, default: []].append(f.path)
        }
        var out: [DuplicateGroup] = []
        for (key, paths) in groups where paths.count > 1 {
            let size = Int64(key.split(separator: "|").first ?? "0") ?? 0
            let dfs = paths.map { p -> DupFile in
                let mod = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date
                return DupFile(path: p, modified: mod)
            }.sorted { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
            out.append(DuplicateGroup(size: size, files: dfs))
        }
        return out.sorted { $0.wasted > $1.wasted }
    }

    static func normalizedName(_ name: String) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension.lowercased()
        var base = ns.deletingPathExtension.lowercased()
        let patterns = [
            #"^(copy of|kopyası|kopya)\s+"#,
            #"\s*\(\d+\)$"#,
            #"\s*[-_]?\s*(copy|kopya|kopyası|kopyasi)(\s*\d+)?$"#,
            #"\s*\(\d+\)$"#,
        ]
        for p in patterns {
            base = base.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        base = base.trimmingCharacters(in: .whitespaces)
        return ext.isEmpty ? base : base + "." + ext
    }

    private static func partialHash(path: String, size: Int64) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        if let head = try? h.read(upToCount: edge) { hasher.update(data: head) }
        if size > Int64(edge * 2) {
            try? h.seek(toOffset: UInt64(size) - UInt64(edge))
            if let tail = try? h.read(upToCount: edge) { hasher.update(data: tail) }
        } else if let rest = try? h.readToEnd() {
            hasher.update(data: rest)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func fullHash(path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data? = autoreleasepool { try? h.read(upToCount: 1 << 20) }
            guard let c = chunk, !c.isEmpty else { break }
            hasher.update(data: c)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
