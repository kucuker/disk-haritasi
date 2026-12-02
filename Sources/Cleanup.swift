import Foundation
import AppKit

// Güvenli temizlik.
// İlke: yalnızca yeniden oluşturulabilen dosyalar; yalnızca izin listesindeki konumlar;
// sembolik bağlantı izlenmez; yönetici yetkisi istenmez; dosyalar önce Çöp Sepeti'ne taşınır;
// geliştirici araçlarının önbellekleri aracın kendi resmi komutuyla temizlenir; her işlem kayda yazılır.

enum CleanupGroup: Int, CaseIterable, Identifiable {
    case safe, review
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .safe: return "Güvenli — yeniden oluşturulur"
        case .review: return "Gözden geçir — karar senin"
        }
    }
    var subtitle: String {
        switch self {
        case .safe: return "Uygulamalar ve araçlar bu dosyaları gerektiğinde yeniden oluşturur ya da indirir. İlk açılışlar biraz yavaş olabilir."
        case .review: return "Silinmesi sorun yaratmaz ama içinde saklamak isteyebileceğin şeyler olabilir. Varsayılan olarak seçili değil."
        }
    }
}

enum CleanupAction {
    case trash([URL])
    case command(exe: String, args: [String])
    case emptyTrash
}

struct CleanupItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let group: CleanupGroup
    let size: Int64
    let action: CleanupAction
    var selected: Bool
    var blocked: String? = nil

    var method: (label: String, symbol: String) {
        switch action {
        case .trash: return ("Çöp Sepeti'ne taşınır", "trash")
        case .command: return ("Aracın kendi komutu", "terminal")
        case .emptyTrash: return ("Kalıcı silinir", "exclamationmark.triangle")
        }
    }
}

struct CleanupResult {
    var movedToTrash: Int64 = 0
    var deleted: Int64 = 0
    var done = 0
    var failures: [String] = []
}

@MainActor
final class CleanupModel: ObservableObject {
    @Published var items: [CleanupItem] = []
    @Published var analyzing = false
    @Published var running = false
    @Published var progressText = ""
    @Published var lastResult: CleanupResult?
    @Published var analyzedAt: Date?
    var onFinished: () -> Void = {}

    func total(_ g: CleanupGroup) -> Int64 { items.filter { $0.group == g && $0.blocked == nil }.reduce(0) { $0 + $1.size } }
    var selected: [CleanupItem] { items.filter { $0.selected && $0.blocked == nil } }
    var selectedSize: Int64 { selected.reduce(0) { $0 + $1.size } }

    func toggle(_ id: String) {
        if let i = items.firstIndex(where: { $0.id == id }), items[i].blocked == nil { items[i].selected.toggle() }
    }

    func setAll(_ g: CleanupGroup, _ on: Bool) {
        for i in items.indices where items[i].group == g && items[i].blocked == nil { items[i].selected = on }
    }

    func analyze() {
        guard !analyzing, !running else { return }
        analyzing = true
        let running = NSWorkspace.shared.runningApplications.map {
            (id: $0.bundleIdentifier?.lowercased() ?? "", name: $0.localizedName?.lowercased() ?? "")
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let found = CleanupScanner.candidates(running: running)
            await MainActor.run {
                guard let self else { return }
                self.items = found
                self.analyzedAt = Date()
                self.analyzing = false
            }
        }
    }

    func run(_ chosen: [CleanupItem]) {
        guard !running, !chosen.isEmpty else { return }
        running = true
        lastResult = nil
        // Çöp'ü boşaltmak her zaman en sonda yapılır.
        let ordered = chosen.filter { if case .emptyTrash = $0.action { return false }; return true }
            + chosen.filter { if case .emptyTrash = $0.action { return true }; return false }
        Task.detached(priority: .userInitiated) { [weak self] in
            var result = CleanupResult()
            for item in ordered {
                await MainActor.run { self?.progressText = "\(item.title) temizleniyor…" }
                CleanupRunner.perform(item, into: &result)
            }
            let r = result
            await MainActor.run {
                guard let self else { return }
                self.lastResult = r
                self.running = false
                self.progressText = ""
                self.onFinished()
                self.analyze()
            }
        }
    }

    func emptyTrashNow() {
        let size = CleanupScanner.allocated(CleanupScanner.home.appendingPathComponent(".Trash"))
        run([CleanupItem(id: "trash-now", title: "Çöp Sepeti", detail: "", symbol: "trash", group: .review,
                         size: size, action: .emptyTrash, selected: true)])
    }

    nonisolated static var logURL: URL { CleanupRunner.logURL }
}

// MARK: - Aday bulma

enum CleanupScanner {
    static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    static let minSize: Int64 = 5 * 1_048_576

    static func candidates(running: [(id: String, name: String)]) -> [CleanupItem] {
        var out: [CleanupItem] = []
        let fm = FileManager.default

        // 1) Uygulama önbellekleri: ~/Library/Caches/*
        let caches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        for c in children(caches) {
            let name = c.lastPathComponent
            if ["Homebrew", "pip"].contains(name) { continue } // aracın kendi komutuyla
            let size = allocated(c)
            guard size >= minSize else { continue }
            let isApple = name.hasPrefix("com.apple.")
            let lname = name.lowercased()
            // Temkinli eşleştirme: klasör adı açık bir uygulamanın kimliği, adı ya da kimliğinin bir parçasıysa
            // (ör. "Google" ↔ com.google.Chrome, "Codex" ↔ com.openai.codex) o önbelleğe dokunulmaz.
            let runningMatch = running.first { r in
                if !r.id.isEmpty {
                    if lname == r.id || lname.hasPrefix(r.id + ".") || r.id.hasPrefix(lname + ".") { return true }
                    let parts = r.id.split(separator: ".").dropFirst().map(String.init) // "com" hariç
                    if parts.contains(lname) { return true }
                    if parts.contains(where: { $0.count >= 4 && (lname.hasPrefix($0 + "-") || lname.hasPrefix($0 + "_")) }) { return true }
                }
                if !r.name.isEmpty && (lname == r.name || r.name.hasPrefix(lname + " ") || r.name.split(separator: " ").first.map(String.init) == lname) {
                    return true
                }
                return false
            }
            var detail = "Önbellek · ~/Library/Caches/\(name)"
            if name.hasSuffix(".ShipIt") || lname.contains("updater") { detail = "Eski güncelleme indirmeleri · ~/Library/Caches/\(name)" }
            if isApple { detail = "Apple önbelleği — yalnızca gerekirse · ~/Library/Caches/\(name)" }
            out.append(CleanupItem(
                id: c.path, title: appName(name) ?? name, detail: detail, symbol: "archivebox",
                group: isApple ? .review : .safe, size: size, action: .trash([c]),
                selected: !isApple && runningMatch == nil,
                blocked: runningMatch.map { _ in "Uygulama şu an açık — kapatınca temizlenebilir" }))
        }

        // 2) Geliştirici araçları: resmi temizlik komutları
        let brewCache = caches.appendingPathComponent("Homebrew")
        if let brew = firstExisting(["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]) {
            let s = allocated(brewCache)
            if s >= minSize {
                out.append(CleanupItem(id: "tool-brew", title: "Homebrew indirme önbelleği",
                                       detail: "brew cleanup --prune=all -s · kurulu paketlere dokunmaz",
                                       symbol: "shippingbox", group: .safe, size: s,
                                       action: .command(exe: brew, args: ["cleanup", "--prune=all", "-s"]), selected: true))
            }
        }
        if let npm = firstExisting(["/opt/homebrew/bin/npm", "/usr/local/bin/npm"]) {
            let s = allocated(home.appendingPathComponent(".npm/_cacache"))
            if s >= minSize {
                out.append(CleanupItem(id: "tool-npm", title: "npm paket önbelleği",
                                       detail: "npm cache clean --force · projelerdeki node_modules klasörlerine dokunmaz",
                                       symbol: "shippingbox", group: .safe, size: s,
                                       action: .command(exe: npm, args: ["cache", "clean", "--force"]), selected: true))
            }
        }
        let pipCache = caches.appendingPathComponent("pip")
        let clt = fm.fileExists(atPath: "/Library/Developer/CommandLineTools") || fm.fileExists(atPath: "/Applications/Xcode.app")
        if let py = firstExisting(["/opt/homebrew/bin/python3", "/usr/local/bin/python3"] + (clt ? ["/usr/bin/python3"] : [])) {
            let s = allocated(pipCache)
            if s >= minSize {
                out.append(CleanupItem(id: "tool-pip", title: "pip paket önbelleği",
                                       detail: "python3 -m pip cache purge · kurulu Python paketlerine dokunmaz",
                                       symbol: "shippingbox", group: .safe, size: s,
                                       action: .command(exe: py, args: ["-m", "pip", "cache", "purge"]), selected: true))
            }
        }

        // 3) 30 günden eski günlükler
        let logs = home.appendingPathComponent("Library/Logs", isDirectory: true)
        var oldLogs: [URL] = []
        var oldLogSize: Int64 = 0
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        if let e = fm.enumerator(at: logs, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey],
                                 options: [], errorHandler: { _, _ in true }) {
            for case let u as URL in e {
                if u.path.contains("/DiskHaritasi/") { continue }
                guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey]),
                      v.isRegularFile == true, let m = v.contentModificationDate, m < cutoff else { continue }
                oldLogs.append(u)
                oldLogSize += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        if oldLogSize >= 1_048_576 {
            out.append(CleanupItem(id: "logs", title: "30 günden eski günlük dosyaları",
                                   detail: "\(Fmt.count(oldLogs.count)) dosya · ~/Library/Logs", symbol: "doc.text.magnifyingglass",
                                   group: .safe, size: oldLogSize, action: .trash(oldLogs), selected: true))
        }

        // 4) Xcode (varsa)
        let derived = home.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true)
        let dd = children(derived)
        let ddSize = dd.reduce(Int64(0)) { $0 + allocated($1) }
        if ddSize >= minSize {
            out.append(CleanupItem(id: "xcode-derived", title: "Xcode DerivedData", detail: "Derleme ara dosyaları; Xcode yeniden üretir",
                                   symbol: "hammer", group: .safe, size: ddSize, action: .trash(dd), selected: true))
        }
        let simCaches = home.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true)
        let sc = children(simCaches)
        let scSize = sc.reduce(Int64(0)) { $0 + allocated($1) }
        if scSize >= minSize {
            out.append(CleanupItem(id: "sim-caches", title: "Simülatör önbellekleri", detail: "~/Library/Developer/CoreSimulator/Caches",
                                   symbol: "iphone", group: .safe, size: scSize, action: .trash(sc), selected: true))
        }
        for c in children(home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport", isDirectory: true)) {
            let s = allocated(c)
            if s >= minSize {
                out.append(CleanupItem(id: c.path, title: "iOS DeviceSupport: \(c.lastPathComponent)",
                                       detail: "Eski iOS sürümleri için hata ayıklama dosyaları", symbol: "iphone",
                                       group: .review, size: s, action: .trash([c]), selected: false))
            }
        }

        // 5) İndirilenler'deki kurulum dosyaları
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        let installerExts: Set<String> = ["dmg", "pkg", "iso", "xip", "mpkg"]
        var dl: [URL] = []
        for c in children(downloads) {
            if installerExts.contains(c.pathExtension.lowercased()) { dl.append(c) }
            else if isDir(c) { dl += children(c).filter { installerExts.contains($0.pathExtension.lowercased()) } }
        }
        for u in dl {
            let s = allocated(u)
            guard s >= 1_048_576 else { continue }
            let mod = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            out.append(CleanupItem(id: u.path, title: u.lastPathComponent,
                                   detail: "Kurulum dosyası · İndirilenler · \(relative(mod))", symbol: "shippingbox.and.arrow.backward",
                                   group: .review, size: s, action: .trash([u]), selected: false))
        }

        // 6) ~/.cache (araç önbellekleri; içinde indirilmiş modeller olabilir)
        for c in children(home.appendingPathComponent(".cache", isDirectory: true)) {
            let s = allocated(c)
            guard s >= minSize else { continue }
            let n = c.lastPathComponent
            let detail = n.lowercased().contains("huggingface") || n.lowercased().contains("torch")
                ? "İndirilmiş yapay zekâ modelleri olabilir; yeniden indirmek uzun sürebilir · ~/.cache/\(n)"
                : "Araç önbelleği · ~/.cache/\(n)"
            out.append(CleanupItem(id: c.path, title: n, detail: detail, symbol: "externaldrive",
                                   group: .review, size: s, action: .trash([c]), selected: false))
        }

        // 7) Eski iPhone/iPad yedekleri
        for c in children(home.appendingPathComponent("Library/Application Support/MobileSync/Backup", isDirectory: true)) {
            let s = allocated(c)
            guard s >= minSize else { continue }
            let mod = (try? c.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            out.append(CleanupItem(id: c.path, title: "iPhone/iPad yedeği", detail: "Son değişiklik: \(Fmt.date(mod))",
                                   symbol: "iphone.gen3", group: .review, size: s, action: .trash([c]), selected: false))
        }

        // 8) Çöp Sepeti
        let trashSize = allocated(home.appendingPathComponent(".Trash", isDirectory: true))
        if trashSize >= 1_048_576 {
            out.append(CleanupItem(id: "empty-trash", title: "Çöp Sepeti'ni boşalt",
                                   detail: "Çöp Sepeti'ndeki her şey kalıcı olarak silinir; geri alınamaz", symbol: "trash.slash",
                                   group: .review, size: trashSize, action: .emptyTrash, selected: false))
        }

        return out.sorted { $0.group.rawValue != $1.group.rawValue ? $0.group.rawValue < $1.group.rawValue : $0.size > $1.size }
    }

    // MARK: Yardımcılar

    static func children(_ dir: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])) ?? []
        return items.filter { $0.lastPathComponent != ".DS_Store" && !isSymlink($0) }
    }

    static func isSymlink(_ u: URL) -> Bool {
        var st = stat()
        return lstat(u.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    static func isDir(_ u: URL) -> Bool {
        var st = stat()
        return lstat(u.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    /// Diskte gerçekten kaplanan alan (sembolik bağlantılar izlenmez).
    static func allocated(_ u: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if !isDir(u) {
            return Int64((try? u.resourceValues(forKeys: Set(keys)))?.totalFileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                if let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true {
                    total += Int64(v.totalFileAllocatedSize ?? 0)
                }
            }
        }
        return total
    }

    static func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func appName(_ bundleID: String) -> String? {
        guard bundleID.contains("."), let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }

    static func relative(_ d: Date?) -> String {
        guard let d else { return "tarih yok" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "tr_TR")
        return f.localizedString(for: d, relativeTo: Date())
    }
}

// MARK: - Uygulama

enum CleanupRunner {
    /// Dokunulmasına izin verilen kökler. Bunların dışındaki hiçbir yol işlenmez.
    static var allowedRoots: [String] {
        let h = NSHomeDirectory()
        return [
            h + "/Library/Caches/", h + "/Library/Logs/", h + "/Downloads/", h + "/.cache/",
            h + "/Library/Developer/Xcode/DerivedData/", h + "/Library/Developer/Xcode/iOS DeviceSupport/",
            h + "/Library/Developer/CoreSimulator/Caches/", h + "/Library/Application Support/MobileSync/Backup/",
        ]
    }

    static func isAllowed(_ u: URL) -> Bool {
        let p = u.standardizedFileURL.path
        if p.contains("/../") { return false }
        return allowedRoots.contains { p.hasPrefix($0) && p.count > $0.count }
    }

    static func perform(_ item: CleanupItem, into r: inout CleanupResult) {
        switch item.action {
        case .trash(let urls):
            var ok = 0
            for u in urls {
                guard isAllowed(u), !CleanupScanner.isSymlink(u) else {
                    log("ATLANDI (izin listesi dışında): \(u.path)")
                    r.failures.append("\(u.lastPathComponent): izin verilen bir konumda değil")
                    continue
                }
                do {
                    try FileManager.default.trashItem(at: u, resultingItemURL: nil)
                    ok += 1
                    log("ÇÖPE TAŞINDI: \(u.path)")
                } catch {
                    r.failures.append("\(u.lastPathComponent): \(error.localizedDescription)")
                    log("HATA: \(u.path) — \(error.localizedDescription)")
                }
            }
            if ok > 0 {
                r.movedToTrash += urls.count == ok ? item.size : item.size * Int64(ok) / Int64(max(urls.count, 1))
                r.done += 1
            }

        case .command(let exe, let args):
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            env["HOMEBREW_NO_ENV_HINTS"] = "1"
            p.environment = env
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            let cmd = ([exe] + args).joined(separator: " ")
            do {
                try p.run()
                let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    r.deleted += item.size
                    r.done += 1
                    log("KOMUT: \(cmd) — tamam")
                } else {
                    let tail = out.split(separator: "\n").suffix(2).joined(separator: " ")
                    r.failures.append("\(item.title): \(tail)")
                    log("KOMUT HATASI: \(cmd) — \(tail)")
                }
            } catch {
                r.failures.append("\(item.title): \(error.localizedDescription)")
                log("KOMUT ÇALIŞMADI: \(cmd) — \(error.localizedDescription)")
            }

        case .emptyTrash:
            let trash = CleanupScanner.home.appendingPathComponent(".Trash", isDirectory: true)
            var freed: Int64 = 0
            for u in (try? FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)) ?? [] {
                guard u.standardizedFileURL.path.hasPrefix(trash.path + "/") else { continue }
                let s = CleanupScanner.allocated(u)
                do {
                    try FileManager.default.removeItem(at: u)
                    freed += s
                } catch {
                    r.failures.append("\(u.lastPathComponent): \(error.localizedDescription)")
                }
            }
            r.deleted += freed
            r.done += 1
            log("ÇÖP SEPETİ BOŞALTILDI: \(Fmt.bytes(freed))")
        }
    }

    static var logURL: URL {
        let d = CleanupScanner.home.appendingPathComponent("Library/Logs/DiskHaritasi", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("temizlik.log")
    }

    static func log(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = "[\(f.string(from: Date()))] \(line)\n"
        let url = logURL
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }
}
