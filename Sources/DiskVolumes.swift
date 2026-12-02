import SwiftUI
import Foundation

/// APFS kabındaki birimler (diskutil apfs list -plist). Finder'da görünmeyen sistem alanlarını gösterir.
struct DiskSummary {
    struct Volume: Identifiable {
        let id: String
        let name: String
        let role: String
        let used: Int64
    }
    let container: String
    let total: Int64
    let free: Int64
    let volumes: [Volume]
    var used: Int64 { total - free }

    func used(role: String) -> Int64 { volumes.filter { $0.role == role }.reduce(0) { $0 + $1.used } }

    static func load() -> DiskSummary? {
        // Önyükleme diskinin kabı: "/" → /dev/disk3s1s1 → disk3
        var fs = statfs()
        guard statfs("/", &fs) == 0 else { return nil }
        let from = withUnsafeBytes(of: fs.f_mntfromname) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let dev = from.replacingOccurrences(of: "/dev/", with: "")
        guard let r = dev.range(of: #"^disk\d+"#, options: .regularExpression) else { return nil }
        let containerDisk = String(dev[r])

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = ["apfs", "list", "-plist"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let containers = plist["Containers"] as? [[String: Any]],
              let c = containers.first(where: { ($0["ContainerReference"] as? String) == containerDisk })
        else { return nil }

        let vols: [Volume] = (c["Volumes"] as? [[String: Any]] ?? []).map { v in
            Volume(id: v["DeviceIdentifier"] as? String ?? UUID().uuidString,
                   name: v["Name"] as? String ?? "?",
                   role: (v["Roles"] as? [String])?.first ?? "",
                   used: (v["CapacityInUse"] as? NSNumber)?.int64Value ?? 0)
        }
        return DiskSummary(container: containerDisk,
                           total: (c["CapacityCeiling"] as? NSNumber)?.int64Value ?? 0,
                           free: (c["CapacityFree"] as? NSNumber)?.int64Value ?? 0,
                           volumes: vols)
    }
}

/// Diskin tamamı: dosyalar + Finder'da görünmeyen sistem alanları + boş alan.
struct DiskSummaryCard: View {
    @EnvironmentObject var model: AppModel

    struct Row: Identifiable {
        let id: String
        let title: String
        let detail: String
        let size: Int64
        let color: Color
        var note: String? = nil
        var noteIsAction = false
    }

    var rows: [Row] {
        guard let d = model.diskSummary else { return [] }
        let driveLocal = model.driveLocalSize
        let data = max(d.used(role: "Data") - (driveLocal ?? 0), 0)
        var r: [Row] = []
        var dataDetail = "Kullanıcı klasörleri, uygulamalar ve veriler"
        if let root = model.root, root.url.path == "/" {
            dataDetail += " · son taramada \(Fmt.bytes(root.size)) dosya görüldü"
        }
        r.append(Row(id: "data", title: "Dosyaların ve uygulamaların", detail: dataDetail, size: data, color: Theme.series[0]))
        if let driveLocal {
            r.append(Row(id: "drive", title: "Google Drive (bu Mac'te)", detail: "İndirilmiş / çevrimdışı Drive dosyaları; taramalarda ayrı tutulur",
                         size: driveLocal, color: Theme.series[6]))
        } else if !CloudFolders.googleDriveRoots.isEmpty {
            r.append(Row(id: "drive", title: "Google Drive (bu Mac'te)", detail: "Boyutu görmek için Drive'ı bir kez tara",
                         size: 0, color: Theme.series[6], note: "Google Drive'a git", noteIsAction: true))
        }
        r.append(Row(id: "system", title: "macOS sistemi", detail: "Mühürlü sistem birimi; değiştirilemez ve silinemez",
                     size: d.used(role: "System"), color: Color(hex: 0x8B8A85)))
        // Apple silicon'da 6–12 GB normal: macOS'un sistem kitaplıkları (dyld önbellekleri, Safari) ve
        // Rosetta için x86 önbellekleri "cryptex" olarak burada durur. Güncelleme indirilince geçici olarak büyür.
        let preboot = d.used(role: "Preboot")
        r.append(Row(id: "preboot", title: "Preboot", detail: "macOS'un sistem kitaplıkları (cryptex), Rosetta önbellekleri ve açılış dosyaları — 6–12 GB normal",
                     size: preboot, color: Theme.series[3],
                     note: preboot > 14_000_000_000 ? "Normalden büyük: büyük ihtimalle indirilmiş ama kurulmamış bir macOS güncellemesi var; kurunca küçülür" : nil))
        r.append(Row(id: "vm", title: "Sanal bellek (VM)", detail: "Takas (swap) ve uyku dosyası; macOS kendisi yönetir, yeniden başlatınca küçülebilir",
                     size: d.used(role: "VM"), color: Theme.series[1]))
        r.append(Row(id: "recovery", title: "Recovery ve Update", detail: "Kurtarma sistemi ve güncelleme alanı; dokunulmamalı",
                     size: d.used(role: "Recovery") + d.used(role: "Update"), color: Theme.series[4]))
        let known: Set<String> = ["Data", "System", "Preboot", "VM", "Recovery", "Update"]
        let other = d.volumes.filter { !known.contains($0.role) }.reduce(Int64(0)) { $0 + $1.used }
        if other > 0 {
            r.append(Row(id: "other", title: "Diğer birimler", detail: d.volumes.filter { !known.contains($0.role) }.map(\.name).joined(separator: ", "),
                         size: other, color: Theme.other))
        }
        r.append(Row(id: "free", title: "Boş alan", detail: "Kullanılabilir alan", size: d.free, color: Color(hex: 0xE4E6EB)))
        return r
    }

    var body: some View {
        if let d = model.diskSummary {
            let data = rows
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    CardTitle(title: "Diskin tamamı",
                              subtitle: "\(Fmt.bytes(d.total)) SSD · \(Fmt.bytes(d.used)) dolu · \(Fmt.bytes(d.free)) boş — Finder'da görünmeyen sistem alanları dahil")
                    Spacer()
                    Text(Fmt.percent(d.used, of: d.total) + " dolu")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Double(d.free) / Double(max(d.total, 1)) < 0.1 ? Theme.danger : Theme.ink2)
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(data.filter { $0.size > 0 }) { r in
                            Rectangle().fill(r.color)
                                .frame(width: max(2, (geo.size.width - CGFloat(data.count) * 2) * CGFloat(r.size) / CGFloat(max(d.total, 1))))
                                .help("\(r.title): \(Fmt.bytes(r.size))")
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .frame(height: 20)

                VStack(spacing: 2) {
                    ForEach(data) { r in
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 3).fill(r.color).frame(width: 10, height: 10).padding(.top, 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                                Text(r.detail).font(.system(size: 11)).foregroundStyle(Theme.muted)
                                if let note = r.note {
                                    if r.noteIsAction {
                                        Button(note) { model.section = .drive }.buttonStyle(.link).font(.system(size: 11))
                                    } else {
                                        Label(note, systemImage: "lightbulb").font(.system(size: 11)).foregroundStyle(Color(hex: 0xB76E00))
                                    }
                                }
                            }
                            Spacer()
                            Text(r.size > 0 ? Fmt.bytes(r.size) : "—").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            Text(Fmt.percent(r.size, of: d.total)).font(.system(size: 11)).foregroundStyle(Theme.muted)
                                .monospacedDigit().frame(width: 50, alignment: .trailing)
                        }
                        .padding(.vertical, 6).padding(.horizontal, 6)
                    }
                }
            }
            .card()
        }
    }
}
