import Foundation
import SwiftUI
import AppKit

enum AppSection: String, CaseIterable, Identifiable {
    case overview, types, largest, duplicates, cleanup, drive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "Genel Bakış"
        case .types: return "Dosya Türleri"
        case .largest: return "En Büyük Dosyalar"
        case .duplicates: return "Kopya Dosyalar"
        case .cleanup: return "Temizlik"
        case .drive: return "Google Drive"
        }
    }
    var symbol: String {
        switch self {
        case .overview: return "chart.pie"
        case .types: return "square.grid.2x2"
        case .largest: return "arrow.up.doc"
        case .duplicates: return "doc.on.doc"
        case .cleanup: return "sparkles"
        case .drive: return "icloud"
        }
    }
}

enum Permissions {
    /// Tam Disk Erişimi yoksa TCC veritabanı açılamaz (izin penceresi de çıkmaz).
    /// Yalnızca Tam Disk Erişimi ile okunabilen konumlar. Bunlar izin penceresi açmaz; izin yoksa sessizce reddedilir.
    /// macOS sürümleri arasında korunan konumlar değişebildiği için tek bir dosyaya güvenilmez.
    static var probePaths: [String] {
        let h = NSHomeDirectory()
        return [
            h + "/Library/Application Support/com.apple.TCC/TCC.db",
            h + "/Library/Safari",
            h + "/Library/Mail",
            h + "/Library/Messages",
            h + "/.Trash",
            h + "/Library/Containers/com.apple.Safari",
            "/Library/Application Support/com.apple.TCC/TCC.db",
        ]
    }

    /// (yol, var mı, okunabildi mi, hata)
    static func probe() -> [(String, Bool, Bool, String)] {
        let fm = FileManager.default
        return probePaths.map { p in
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: p, isDirectory: &isDir) else { return (p, false, false, "yok") }
            if isDir.boolValue {
                do { _ = try fm.contentsOfDirectory(atPath: p); return (p, true, true, "") }
                catch { return (p, true, false, (error as NSError).localizedDescription) }
            }
            let fd = open(p, O_RDONLY)
            if fd >= 0 { close(fd); return (p, true, true, "") }
            return (p, true, false, String(cString: strerror(errno)))
        }
    }

    static func hasFullDiskAccess() -> Bool {
        probe().contains { $0.1 && $0.2 }
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Ana klasör, tüm disk ya da Kitaplık gibi hedefler macOS'tan birden fazla izin sorusu tetikler.
    static func needsManyPrompts(_ url: URL) -> Bool {
        let home = NSHomeDirectory()
        let p = url.standardizedFileURL.path
        return p == "/" || p == "/Users" || p == home || p == home + "/Library"
    }
}

struct VolumeInfo {
    let name: String
    let total: Int64
    let available: Int64
    var used: Int64 { total - available }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var section: AppSection = .overview
    @Published var root: FolderNode?
    @Published var current: FolderNode?
    @Published var isScanning = false
    @Published var scanFiles = 0
    @Published var scanBytes: Int64 = 0
    @Published var scanPath = ""
    @Published var scanDuration: TimeInterval = 0
    @Published var inaccessible = 0
    @Published var volume: VolumeInfo?
    @Published var recents: [String] = UserDefaults.standard.stringArray(forKey: "recents") ?? []

    // Kopyalar
    @Published var dupGroups: [DuplicateGroup] = [] { didSet { dupGroupsChanged() } }
    /// Her çizimde yüz binlerce grubu dolaşmamak için önceden hesaplanır.
    private(set) var totalWasted: Int64 = 0
    private(set) var dupExtraCount = 0
    private(set) var selectedBytes: Int64 = 0
    private var dupSizeByPath: [String: Int64] = [:]
    /// Dosya türleri ekranı için tek seferde, arka planda hazırlanan özet.
    @Published var typeIndex: TypeIndex?
    @Published var dupSearched = false
    @Published var isFindingDups = false
    @Published var dupPhase = ""
    @Published var dupProgress: Double = 0
    @Published var dupMinSize: Int64 = 100 * 1024
    @Published var dupSelection: Set<String> = [] { didSet { recomputeSelectedBytes() } }
    @Published var dupFilter = ""

    @Published var skippedDrives: [String] = []
    @Published var hasFullDiskAccess = Permissions.hasFullDiskAccess()
    /// Tam Disk Erişimi yokken çok izin isteyecek bir tarama onay bekliyor.
    @Published var pendingScan: URL?

    /// Son taramanın tarihi (kayıttan yüklendiyse de)
    @Published var scanDate: Date?
    @Published var isLoadingSnapshot = false
    @Published var driveScanDate: Date?
    @Published var diskSummary: DiskSummary?
    var driveLocalSize: Int64? { driveRoot?.localSize }
    let cleanup = CleanupModel()

    init() {
        cleanup.onFinished = { [weak self] in
            self?.refreshDiskSummary()
            if let r = self?.root { self?.loadVolume(r.url) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hasFullDiskAccess = Permissions.hasFullDiskAccess() }
        }
        refreshDiskSummary()
        restoreLastScans()
    }

    func refreshDiskSummary() {
        Task.detached(priority: .utility) { [weak self] in
            let s = DiskSummary.load()
            await MainActor.run { self?.diskSummary = s }
        }
    }

    // MARK: Son taramayı sakla / geri yükle

    /// Açılışta son taramayı (ve Drive taramasını, kopya sonuçlarını) geri yükler.
    private func restoreLastScans() {
        isLoadingSnapshot = FileManager.default.fileExists(atPath: SnapshotStore.url("son-tarama.bin").path)
        Task.detached(priority: .userInitiated) { [weak self] in
            if let s = SnapshotStore.load(name: "son-tarama.bin") {
                let largest = Array(s.files.sorted { $0.size > $1.size }.prefix(200))
                var dups = SnapshotStore.loadDups()
                // Eski sürümün kaydettiği uygulama/sistem içi kopyaları ele.
                if var d = dups {
                    d.groups = d.groups.compactMap { g in
                        var g = g
                        g.files.removeAll { DuplicateFinder.isProtected($0.path) }
                        return g.files.count > 1 ? g : nil
                    }
                    dups = d
                }
                await MainActor.run {
                    guard let self, self.root == nil, !self.isScanning else { return }
                    self.allFiles = s.files
                    self.largestFiles = largest
                    self.root = s.tree
                    self.current = s.tree
                    self.inaccessible = s.inaccessible
                    self.skippedDrives = s.skippedDrives
                    self.scanFiles = s.tree.fileCount
                    self.scanDuration = s.duration
                    self.scanDate = s.date
                    self.loadVolume(URL(fileURLWithPath: s.rootPath))
                    if let dups {
                        self.dupGroups = dups.groups
                        self.dupMinSize = dups.minSize
                        self.dupSearched = true
                        self.saveDups()   // süzülmüş + sıkıştırılmış biçimde yeniden yaz
                    }
                }
            }
            await MainActor.run { self?.isLoadingSnapshot = false }
            if let d = SnapshotStore.load(name: "drive.bin") {
                await MainActor.run {
                    guard let self, self.driveRoot == nil, !self.driveScanning else { return }
                    self.driveFiles = d.files
                    self.driveRoot = d.tree
                    self.driveCurrent = d.tree
                    self.driveScanDate = d.date
                    self.refindDriveDups()
                }
            }
        }
    }

    private func saveDups() {
        let state = SnapshotStore.DupState(minSize: dupMinSize, groups: dupGroups)
        Task.detached(priority: .utility) { SnapshotStore.saveDups(state) }
    }

    // Google Drive (ayrı tutulur)
    @Published var driveRoot: FolderNode?
    @Published var driveCurrent: FolderNode?
    @Published var driveScanning = false
    @Published var driveScanFiles = 0
    @Published var driveDupGroups: [DuplicateGroup] = []
    @Published var driveDupMinSize: Int64 = 100 * 1024
    private(set) var driveFiles: [ScannedFile] = []
    private var driveCancel = CancelFlag()

    private(set) var allFiles: [ScannedFile] = [] { didSet { rebuildTypeIndex() } }
    private var cancelFlag = CancelFlag()
    private var dupCancel = CancelFlag()

    final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var _v = false
        var value: Bool { lock.lock(); defer { lock.unlock() }; return _v }
        func cancel() { lock.lock(); _v = true; lock.unlock() }
    }

    private func dupGroupsChanged() {
        var w: Int64 = 0, e = 0
        var m: [String: Int64] = [:]
        m.reserveCapacity(dupGroups.count * 3)
        for g in dupGroups {
            w += g.wasted; e += g.files.count - 1
            for f in g.files { m[f.path] = g.size }
        }
        totalWasted = w; dupExtraCount = e; dupSizeByPath = m
        recomputeSelectedBytes()
    }

    private func recomputeSelectedBytes() {
        var s: Int64 = 0
        for p in dupSelection { s += dupSizeByPath[p] ?? 0 }
        selectedBytes = s
    }

    /// allFiles değişince türlere göre sayıları ve her türün en büyük 50 dosyasını arka planda hazırlar.
    private func rebuildTypeIndex() {
        let files = allFiles
        typeIndex = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let idx = TypeIndex.build(files)
            await MainActor.run { if let self, self.allFiles.count == files.count { self.typeIndex = idx } }
        }
    }

    @Published var largestFiles: [ScannedFile] = []

    // MARK: Tarama

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Tara"
        p.message = "Boyutlarını görmek istediğin klasörü seç"
        if p.runModal() == .OK, let url = p.url { scan(url) }
    }

    func scan(_ url: URL, force: Bool = false) {
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        if !force && !hasFullDiskAccess && Permissions.needsManyPrompts(url) {
            pendingScan = url
            return
        }
        if CloudFolders.driveRoot(containing: url.path) != nil {
            section = .drive
            scanDrive(url)
            return
        }
        cancelScan()
        let flag = CancelFlag()
        cancelFlag = flag
        dupCancel.cancel()
        isScanning = true
        scanFiles = 0
        scanBytes = 0
        scanPath = url.path
        root = nil
        current = nil
        dupGroups = []
        dupSearched = false
        dupSelection = []
        largestFiles = []
        addRecent(url.path)
        loadVolume(url)
        let start = Date()

        Task.detached(priority: .userInitiated) { [weak self] in
            let ctx = ScanContext()
            ctx.cancelled = { flag.value }
            ctx.onProgress = { n, b, p in
                Task { @MainActor in
                    guard let self, !flag.value else { return }
                    self.scanFiles = n
                    self.scanBytes = b
                    self.scanPath = p
                }
            }
            let tree = Scanner.scan(root: url, ctx: ctx)
            let files = ctx.files
            let largest = Array(files.sorted { $0.size > $1.size }.prefix(200))
            let inacc = ctx.inaccessible
            let skipped = ctx.skippedDrives
            let fc = ctx.fileCounter
            let duration = Date().timeIntervalSince(start)
            if !flag.value {
                // Yeni tarama eskisinin üzerine yazılır; eski kopya sonuçları artık geçersiz.
                SnapshotStore.remove("kopyalar.json")
                SnapshotStore.save(ScanSnapshot(rootPath: url.path, date: start, duration: duration, inaccessible: inacc,
                                                skippedDrives: skipped, cloud: false, tree: tree, files: files),
                                   name: "son-tarama.bin")
            }
            await MainActor.run {
                guard let self, !flag.value else { return }
                self.scanDate = start
                self.refreshDiskSummary()
                self.allFiles = files
                self.largestFiles = largest
                self.root = tree
                self.current = tree
                self.inaccessible = inacc
                self.skippedDrives = skipped
                self.scanFiles = fc
                self.scanDuration = Date().timeIntervalSince(start)
                self.isScanning = false
            }
        }
    }

    func cancelScan() {
        cancelFlag.cancel()
        if isScanning { isScanning = false }
    }

    func rescan() {
        if let r = root { scan(r.url) }
    }

    private func addRecent(_ path: String) {
        recents.removeAll { $0 == path }
        recents.insert(path, at: 0)
        recents = Array(recents.prefix(6))
        UserDefaults.standard.set(recents, forKey: "recents")
    }

    func loadVolume(_ url: URL) {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeLocalizedNameKey]
        if let v = try? url.resourceValues(forKeys: keys), let total = v.volumeTotalCapacity {
            volume = VolumeInfo(name: v.volumeLocalizedName ?? "Disk",
                                total: Int64(total),
                                available: v.volumeAvailableCapacityForImportantUsage ?? 0)
        }
    }

    // MARK: Gezinme

    func open(_ node: FolderNode) {
        var r = node
        while let p = r.parent { r = p }
        if r === driveRoot { driveCurrent = node } else { current = node }
    }

    // MARK: Google Drive

    /// Yalnızca dosya bilgilerini (ad, boyut, konum) okur; hiçbir dosyayı indirmez.
    func scanDrive(_ url: URL? = nil) {
        guard let target = url ?? CloudFolders.googleDriveRoots.first else { return }
        driveCancel.cancel()
        let flag = CancelFlag()
        driveCancel = flag
        driveScanning = true
        driveScanFiles = 0
        driveRoot = nil
        driveCurrent = nil
        driveDupGroups = []
        let minSize = driveDupMinSize
        Task.detached(priority: .userInitiated) { [weak self] in
            let ctx = ScanContext()
            ctx.cloudMode = true
            ctx.cancelled = { flag.value }
            ctx.onProgress = { n, _, _ in
                Task { @MainActor in
                    guard let self, !flag.value else { return }
                    self.driveScanFiles = n
                }
            }
            let tree = Scanner.scan(root: target, ctx: ctx)
            let files = ctx.files
            let dups = DuplicateFinder.findByName(files: files, minSize: minSize)
            let fc = ctx.fileCounter
            let started = Date()
            if !flag.value {
                SnapshotStore.save(ScanSnapshot(rootPath: target.path, date: started, duration: 0, inaccessible: ctx.inaccessible,
                                                skippedDrives: [], cloud: true, tree: tree, files: files),
                                   name: "drive.bin")
            }
            await MainActor.run {
                guard let self, !flag.value else { return }
                self.driveScanDate = started
                let t = tree
                self.driveFiles = files
                self.driveRoot = t
                self.driveCurrent = t
                self.driveDupGroups = dups
                self.driveScanFiles = fc
                self.driveScanning = false
            }
        }
    }

    func cancelDriveScan() {
        driveCancel.cancel()
        driveScanning = false
    }

    func refindDriveDups() {
        driveDupGroups = DuplicateFinder.findByName(files: driveFiles, minSize: driveDupMinSize)
    }

    // MARK: Kopyalar

    func findDuplicates() {
        guard !allFiles.isEmpty else { return }
        dupCancel.cancel()
        let flag = CancelFlag()
        dupCancel = flag
        isFindingDups = true
        dupProgress = 0
        dupPhase = "Başlıyor…"
        dupSelection = []
        let files = allFiles
        let minSize = dupMinSize
        Task.detached(priority: .userInitiated) { [weak self] in
            var lastReport = Date.distantPast
            let groups = DuplicateFinder.find(files: files, minSize: minSize, cancelled: { flag.value }) { phase, prog in
                let now = Date()
                guard now.timeIntervalSince(lastReport) > 0.08 || prog >= 1 else { return }
                lastReport = now
                Task { @MainActor in
                    guard let self, !flag.value else { return }
                    self.dupPhase = phase
                    self.dupProgress = prog
                }
            }
            await MainActor.run {
                guard let self, !flag.value else { return }
                self.dupGroups = groups
                self.dupSearched = true
                self.saveDups()
                self.isFindingDups = false
            }
        }
    }

    func cancelDuplicates() {
        dupCancel.cancel()
        isFindingDups = false
    }

    /// Her grupta en eski dosyayı (büyük olasılıkla orijinal) bırakıp gerisini seçer.
    func smartSelect() {
        var s = Set<String>()
        for g in dupGroups { for f in g.files.dropFirst() { s.insert(f.path) } }
        dupSelection = s
    }

    func toggle(_ path: String) {
        if dupSelection.contains(path) { dupSelection.remove(path) } else { dupSelection.insert(path) }
    }

    /// Seçilenleri Çöp Sepeti'ne taşır (geri alınabilir). Her grupta en az bir dosya kalır.
    func trashSelected() -> (moved: Int, failed: Int) {
        var moved = 0, failed = 0
        var newGroups: [DuplicateGroup] = []
        for var g in dupGroups {
            let toTrash = g.files.filter { dupSelection.contains($0.path) }
            let keepAtLeastOne = toTrash.count == g.files.count ? Array(toTrash.dropFirst()) : toTrash
            var removed = Set<String>()
            for f in keepAtLeastOne {
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: f.path), resultingItemURL: nil)
                    removed.insert(f.path)
                    moved += 1
                } catch { failed += 1 }
            }
            g.files.removeAll { removed.contains($0.path) }
            if g.files.count > 1 { newGroups.append(g) }
        }
        let removedAll = Set(dupSelection)
        allFiles.removeAll { removedAll.contains($0.path) && !FileManager.default.fileExists(atPath: $0.path) }
        dupGroups = newGroups
        dupSelection = []
        saveDups()
        refreshDiskSummary()
        return (moved, failed)
    }

    var filteredGroups: [DuplicateGroup] {
        let q = dupFilter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return dupGroups }
        return dupGroups.filter { g in g.files.contains { $0.path.lowercased().contains(q) } }
    }

    // MARK: Yardımcılar

    /// Finder'da gösterir. activateFileViewerSelecting gizli klasörlerde (~/Library, .cache…),
    /// paket içlerinde (.app/Contents…) ve artık var olmayan dosyalarda sessizce hiçbir şey yapmaz;
    /// bu yüzden klasörü kökten açıp seçiyor, olmazsa en yakın var olan klasörü açıyoruz.
    static func reveal(_ path: String) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else {
            var dir = (path as NSString).deletingLastPathComponent
            while !dir.isEmpty && dir != "/" && !fm.fileExists(atPath: dir) {
                dir = (dir as NSString).deletingLastPathComponent
            }
            missingAlert(path, openedDir: dir)
            if !dir.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: dir, isDirectory: true)) }
            return
        }
        let parent = (path as NSString).deletingLastPathComponent
        if !NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: parent) {
            NSWorkspace.shared.open(URL(fileURLWithPath: parent, isDirectory: true))
        }
    }

    static func openFile(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { missingAlert(path, openedDir: nil); return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private static func missingAlert(_ path: String, openedDir: String?) {
        let a = NSAlert()
        a.messageText = "Dosya artık burada değil"
        var t = "\((path as NSString).lastPathComponent) son taramadan sonra silinmiş, taşınmış ya da adı değişmiş."
        if let d = openedDir, !d.isEmpty { t += "\n\nEn yakın klasör açılıyor: \(d)" }
        t += "\n\nGüncel liste için yeniden tarayın."
        a.informativeText = t
        a.addButton(withTitle: "Tamam")
        a.runModal()
    }
}
