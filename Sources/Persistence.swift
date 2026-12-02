import Foundation

/// Son taramayı diske yazar ve açılışta geri yükler. Yeni tarama eskisinin üzerine yazar.
/// Biçim: sıkıştırılmış (LZFSE) basit ikili dosya.
struct ScanSnapshot {
    var rootPath: String
    var date: Date
    var duration: Double
    var inaccessible: Int
    var skippedDrives: [String]
    var cloud: Bool
    var tree: FolderNode
    var files: [ScannedFile]
}

enum SnapshotStore {
    static let magic: [UInt8] = Array("DHS2".utf8)

    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("Disk Haritası", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    // MARK: Kaydet

    static func save(_ s: ScanSnapshot, name: String) {
        var w = BinWriter()
        w.bytes(magic)
        w.str(s.rootPath)
        w.f64(s.date.timeIntervalSince1970)
        w.f64(s.duration)
        w.i64(Int64(s.inaccessible))
        w.i64(Int64(s.skippedDrives.count))
        for d in s.skippedDrives { w.str(d) }
        w.u8(s.cloud ? 1 : 0)
        encode(s.tree, &w)
        w.i64(Int64(s.files.count))
        for f in s.files {
            w.i64(f.size)
            w.u8(f.dataless ? 1 : 0)
            w.str(f.path)
        }
        guard let packed = try? (w.data as NSData).compressed(using: .lzfse) as Data else { return }
        let tmp = url(name + ".tmp")
        do {
            try packed.write(to: tmp, options: .atomic)
            _ = try? FileManager.default.removeItem(at: url(name))
            try FileManager.default.moveItem(at: tmp, to: url(name))
        } catch {
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    private static func encode(_ n: FolderNode, _ w: inout BinWriter) {
        w.str(n.name)
        w.i64(n.size); w.i64(n.localSize)
        w.i64(Int64(n.cloudOnlyCount)); w.i64(n.cloudOnlySize)
        w.i64(Int64(n.fileCount)); w.i64(Int64(n.folderCount))
        w.i64(n.smallFilesSize); w.i64(Int64(n.smallFilesCount))
        for c in n.categorySizes { w.i64(c) }
        w.i64(Int64(n.files.count))
        for f in n.files {
            w.str(f.name); w.i64(f.size); w.i64(f.local); w.u8(UInt8(f.category.rawValue))
        }
        w.i64(Int64(n.children.count))
        for c in n.children { encode(c, &w) }
    }

    // MARK: Yükle

    static func load(name: String) -> ScanSnapshot? {
        guard let packed = try? Data(contentsOf: url(name)),
              let raw = try? (packed as NSData).decompressed(using: .lzfse) as Data else { return nil }
        var r = BinReader(raw)
        do {
            guard try r.bytes(magic.count) == magic else { return nil }
            let rootPath = try r.str()
            let date = Date(timeIntervalSince1970: try r.f64())
            let duration = try r.f64()
            let inacc = Int(try r.i64())
            var skipped: [String] = []
            for _ in 0..<Int(try r.i64()) { skipped.append(try r.str()) }
            let cloud = try r.u8() == 1
            let tree = try decode(&r, url: URL(fileURLWithPath: rootPath, isDirectory: true), parent: nil, cloud: cloud)
            let n = Int(try r.i64())
            var files: [ScannedFile] = []
            files.reserveCapacity(n)
            for _ in 0..<n {
                let size = try r.i64()
                let dl = try r.u8() == 1
                files.append(ScannedFile(path: try r.str(), size: size, dataless: dl))
            }
            return ScanSnapshot(rootPath: rootPath, date: date, duration: duration, inaccessible: inacc,
                                skippedDrives: skipped, cloud: cloud, tree: tree, files: files)
        } catch {
            return nil
        }
    }

    private static func decode(_ r: inout BinReader, url: URL?, parent: FolderNode?, cloud: Bool) throws -> FolderNode {
        let name = try r.str()
        let u = url ?? parent!.url.appendingPathComponent(name, isDirectory: true)
        let n = FolderNode(name: name, url: u, parent: parent)
        n.isCloud = cloud
        n.size = try r.i64(); n.localSize = try r.i64()
        n.cloudOnlyCount = Int(try r.i64()); n.cloudOnlySize = try r.i64()
        n.fileCount = Int(try r.i64()); n.folderCount = Int(try r.i64())
        n.smallFilesSize = try r.i64(); n.smallFilesCount = Int(try r.i64())
        for i in 0..<n.categorySizes.count { n.categorySizes[i] = try r.i64() }
        let fc = Int(try r.i64())
        n.files.reserveCapacity(fc)
        for _ in 0..<fc {
            let fname = try r.str()
            let size = try r.i64(), local = try r.i64()
            let cat = FileCategory(rawValue: Int(try r.u8())) ?? .other
            n.files.append(FileItem(name: fname, path: u.appendingPathComponent(fname).path, size: size, local: local, category: cat))
        }
        let cc = Int(try r.i64())
        n.children.reserveCapacity(cc)
        for _ in 0..<cc { n.children.append(try decode(&r, url: nil, parent: n, cloud: cloud)) }
        return n
    }

    // MARK: Kopya sonuçları (JSON)

    struct DupState: Codable {
        var minSize: Int64
        var groups: [DuplicateGroup]
    }

    static func saveDups(_ s: DupState) {
        guard let d = try? JSONEncoder().encode(s) else { return }
        let z = (try? (d as NSData).compressed(using: .lzfse) as Data) ?? d
        try? z.write(to: url("kopyalar.json"), options: .atomic)
    }

    static func loadDups() -> DupState? {
        guard let raw = try? Data(contentsOf: url("kopyalar.json")) else { return nil }
        // Eski sürümler düz JSON yazıyordu; yenisi sıkıştırılmış.
        let d = raw.first == UInt8(ascii: "{") ? raw : ((try? (raw as NSData).decompressed(using: .lzfse) as Data) ?? raw)
        return try? JSONDecoder().decode(DupState.self, from: d)
    }

    static func remove(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }
}

// MARK: - Basit ikili okuyucu/yazıcı

struct BinWriter {
    var data = Data()
    mutating func bytes(_ b: [UInt8]) { data.append(contentsOf: b) }
    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func i64(_ v: Int64) {
        var x = v.littleEndian
        withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
    }
    mutating func f64(_ v: Double) { i64(Int64(bitPattern: v.bitPattern)) }
    mutating func str(_ s: String) {
        let u = Array(s.utf8)
        i64(Int64(u.count))
        data.append(contentsOf: u)
    }
}

struct BinReader {
    enum Err: Error { case eof }
    let b: [UInt8]
    var o = 0
    init(_ d: Data) { b = [UInt8](d) }
    mutating func bytes(_ n: Int) throws -> [UInt8] {
        guard o + n <= b.count else { throw Err.eof }
        defer { o += n }
        return Array(b[o..<o + n])
    }
    mutating func u8() throws -> UInt8 {
        guard o < b.count else { throw Err.eof }
        defer { o += 1 }
        return b[o]
    }
    mutating func i64() throws -> Int64 {
        guard o + 8 <= b.count else { throw Err.eof }
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(b[o + i]) << (8 * UInt64(i)) }
        o += 8
        return Int64(bitPattern: v)
    }
    mutating func f64() throws -> Double { Double(bitPattern: UInt64(bitPattern: try i64())) }
    mutating func str() throws -> String {
        let n = Int(try i64())
        guard n >= 0, o + n <= b.count else { throw Err.eof }
        defer { o += n }
        return String(decoding: b[o..<o + n], as: UTF8.self)
    }
}
