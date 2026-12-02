import SwiftUI
import Charts
import AppKit

/// Bir klasörün içindeki tek bir öğe (alt klasör, büyük dosya ya da küçük dosyalar toplamı).
struct Entry: Identifiable {
    enum Kind { case folder(FolderNode), file(FileItem), smallFiles(Int) }
    let id: String
    let name: String
    let size: Int64
    let kind: Kind
    /// Bulut klasörlerinde: bu Mac'te kaplanan alan
    var local: Int64? = nil

    var symbol: String {
        switch kind {
        case .folder(let n): return n.url.pathExtension == "app" ? "app" : "folder.fill"
        case .file(let f): return f.category.symbol
        case .smallFiles: return "doc.on.doc"
        }
    }
    var iconColor: Color {
        switch kind {
        case .folder: return Theme.accent
        case .file(let f): return f.category.color
        case .smallFiles: return Theme.muted
        }
    }
    var path: String? {
        switch kind {
        case .folder(let n): return n.url.path
        case .file(let f): return f.path
        case .smallFiles: return nil
        }
    }
    var folder: FolderNode? { if case .folder(let n) = kind { return n } else { return nil } }
}

extension FolderNode {
    var entries: [Entry] {
        if let c = cachedEntries { return c }
        var e: [Entry] = children.map { Entry(id: $0.url.path, name: $0.name, size: $0.size, kind: .folder($0), local: isCloud ? $0.localSize : nil) }
        e += files.map { Entry(id: $0.path, name: $0.name, size: $0.size, kind: .file($0), local: isCloud ? $0.local : nil) }
        if smallFilesCount > 0 {
            e.append(Entry(id: url.path + "#small", name: "\(Fmt.count(smallFilesCount)) küçük dosya (< 1 MB)", size: smallFilesSize, kind: .smallFiles(smallFilesCount)))
        }
        let sorted = e.sorted { $0.size > $1.size }
        cachedEntries = sorted
        return sorted
    }
}

struct Slice: Identifiable {
    let id: String
    let name: String
    let size: Int64
    let color: Color
    let start: Double // 0…1
    let end: Double
    let node: FolderNode?
}

struct OverviewView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let node = model.current, let root = model.root {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Breadcrumb(node: node)
                    if node === root, let d = model.scanDate {
                        Label("Son tarama: \(Fmt.date(d)) · \(Fmt.count(root.fileCount)) dosya — yeni tarama bunun üzerine yazar",
                              systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                    if !model.hasFullDiskAccess && model.inaccessible > 0 && node === root {
                        PermissionBanner(inaccessible: model.inaccessible)
                    }
                    if !model.skippedDrives.isEmpty && node === root {
                        DriveSkippedNote()
                    }
                    statRow(node: node, root: root)
                    if node === root && root.url.path == "/" {
                        DiskSummaryCard()
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 18) {
                            DonutCard(node: node).frame(minWidth: 540, maxWidth: .infinity)
                            TypeBarsCard(node: node).frame(minWidth: 400, maxWidth: .infinity)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 18) {
                            DonutCard(node: node)
                            TypeBarsCard(node: node)
                        }
                    }
                    ContentsCard(node: node)
                }
                .padding(24)
            }
        }
    }

    @ViewBuilder func statRow(node: FolderNode, root: FolderNode) -> some View {
        HStack(spacing: 14) {
            StatTile(label: "Toplam boyut", value: Fmt.bytes(node.size),
                     detail: node === root ? "Taranan klasörün tamamı" : "Taramanın \(Fmt.percent(node.size, of: root.size))'i",
                     symbol: "externaldrive.fill")
            StatTile(label: "Dosya", value: Fmt.count(node.fileCount),
                     detail: "\(Fmt.count(node.folderCount)) alt klasör", symbol: "doc.fill", tint: Theme.series[2])
            StatTile(label: "En büyük öğe", value: node.entries.first.map { Fmt.bytes($0.size) } ?? "—",
                     detail: node.entries.first?.name, symbol: "arrow.up.right", tint: Theme.series[1])
            StatTile(label: "Kopyalardan kazanılabilir",
                     value: model.dupSearched ? Fmt.bytes(model.totalWasted) : "Taranmadı",
                     detail: model.dupSearched ? "\(Fmt.count(model.dupGroups.count)) kopya grubu" : "Kopya Dosyalar bölümüne git",
                     symbol: "doc.on.doc.fill", tint: Theme.series[6])
                .onTapGesture { model.section = .duplicates }
        }
    }
}

// MARK: - Yol çubuğu

struct Breadcrumb: View {
    @EnvironmentObject var model: AppModel
    let node: FolderNode

    var body: some View {
        HStack(spacing: 6) {
            Button { if let p = node.parent { model.open(p) } } label: {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
            }
            .buttonStyle(.plain)
            .disabled(node.parent == nil)
            .opacity(node.parent == nil ? 0.4 : 1)
            .help("Üst klasöre çık")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(node.pathChain.enumerated()), id: \.offset) { i, n in
                        if i > 0 {
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                        }
                        Button { model.open(n) } label: {
                            Text(n.name)
                                .font(.system(size: 13, weight: n === node ? .semibold : .regular))
                                .foregroundStyle(n === node ? Theme.ink : Theme.ink2)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(n === node ? Theme.card : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer()
            Button { AppModel.reveal(node.url.path) } label: { Label("Finder'da Göster", systemImage: "arrow.up.forward.app") }
                .buttonStyle(SoftButtonStyle())
        }
    }
}

// MARK: - Halka grafik

struct DonutCard: View {
    @EnvironmentObject var model: AppModel
    let node: FolderNode
    var _hovered = State<String?>(initialValue: nil)
    var hovered: String? { get { _hovered.wrappedValue } nonmutating set { _hovered.wrappedValue = newValue } }

    var slices: [Slice] {
        let entries = node.entries.filter { $0.size > 0 }
        let total = max(entries.reduce(Int64(0)) { $0 + $1.size }, 1)
        let top = Array(entries.prefix(7))
        let rest = entries.dropFirst(7).reduce(Int64(0)) { $0 + $1.size }
        var out: [Slice] = []
        var acc = 0.0
        for (i, e) in top.enumerated() {
            let f = Double(e.size) / Double(total)
            out.append(Slice(id: e.id, name: e.name, size: e.size, color: Theme.blueRamp[i], start: acc, end: acc + f, node: e.folder))
            acc += f
        }
        if rest > 0 {
            out.append(Slice(id: "__other", name: "Diğer (\(entries.count - 7) öğe)", size: rest, color: Theme.other, start: acc, end: 1, node: nil))
        }
        return out
    }

    var body: some View {
        let data = slices
        let focus = data.first { $0.id == hovered }
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: "Klasör dağılımı", subtitle: "Bir dilime tıklayarak klasörün içine gir")
            HStack(alignment: .center, spacing: 20) {
                Chart(data) { s in
                    SectorMark(angle: .value("Boyut", Double(s.size)),
                               innerRadius: .ratio(0.64),
                               outerRadius: .ratio(hovered == s.id ? 1.0 : 0.95),
                               angularInset: 1.2)
                        .cornerRadius(4)
                        .foregroundStyle(s.color)
                        .opacity(hovered == nil || hovered == s.id ? 1 : 0.35)
                }
                .chartLegend(.hidden)
                .chartBackground { proxy in
                    GeometryReader { geo in
                        if let pf = proxy.plotFrame {
                            let f = geo[pf]
                            VStack(spacing: 2) {
                                Text(focus.map { Fmt.bytes($0.size) } ?? Fmt.bytes(node.size))
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                    .monospacedDigit()
                                Text(focus?.name ?? "toplam")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.ink2)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: f.width * 0.5)
                                if let focus {
                                    Text(Fmt.percent(focus.size, of: node.size))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                            .position(x: f.midX, y: f.midY)
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let p): hovered = hit(p, size: geo.size, data: data)?.id
                                case .ended: hovered = nil
                                }
                            }
                            .onTapGesture { p in
                                if let s = hit(p, size: geo.size, data: data), let n = s.node {
                                    hovered = nil
                                    model.open(n)
                                }
                            }
                    }
                }
                .frame(width: 200, height: 200)
                .animation(.easeOut(duration: 0.15), value: hovered)

                VStack(alignment: .leading, spacing: 7) {
                    ForEach(data) { s in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3).fill(s.color).frame(width: 10, height: 10)
                            Text(s.name).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 6)
                            Text(Fmt.bytes(s.size)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2).monospacedDigit().fixedSize()
                            Text(Fmt.percent(s.size, of: node.size)).font(.system(size: 11)).foregroundStyle(Theme.muted).monospacedDigit().frame(width: 46, alignment: .trailing)
                        }
                        .padding(.vertical, 2).padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(hovered == s.id ? Theme.accentSoft : .clear))
                        .contentShape(Rectangle())
                        .onHover { h in hovered = h ? s.id : (hovered == s.id ? nil : hovered) }
                        .onTapGesture { if let n = s.node { model.open(n) } }
                    }
                }
                .frame(minWidth: 260, maxWidth: .infinity)
                .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    private func hit(_ p: CGPoint, size: CGSize, data: [Slice]) -> Slice? {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let dx = p.x - c.x, dy = p.y - c.y
        let r = sqrt(dx * dx + dy * dy)
        let outer = min(size.width, size.height) / 2
        guard r <= outer, r >= outer * 0.55 else { return nil }
        var a = atan2(dx, -dy) // 12 yönünden saat yönünde
        if a < 0 { a += 2 * .pi }
        let f = a / (2 * .pi)
        return data.first { f >= $0.start && f < $0.end }
    }
}

// MARK: - Dosya türü çubukları

struct TypeBarsCard: View {
    @EnvironmentObject var model: AppModel
    let node: FolderNode
    var showDetails = true
    var _hovered = State<String?>(initialValue: nil)
    var hovered: String? { get { _hovered.wrappedValue } nonmutating set { _hovered.wrappedValue = newValue } }

    struct Row: Identifiable { let cat: FileCategory; let size: Int64; var id: String { cat.title } }

    var body: some View {
        let rows = FileCategory.allCases
            .map { Row(cat: $0, size: node.categorySizes[$0.rawValue]) }
            .filter { $0.size > 0 }
            .sorted { $0.size > $1.size }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                CardTitle(title: "Dosya türleri", subtitle: "Bu klasördeki alanın türlere göre dağılımı")
                Spacer()
                if showDetails {
                    Button("Ayrıntılar") { model.section = .types }.buttonStyle(SoftButtonStyle())
                }
            }
            if rows.isEmpty {
                Text("Bu klasörde dosya yok").foregroundStyle(Theme.muted).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                BarList(data: rows.map { r in
                    BarDatum(id: r.id, label: r.cat.title, value: r.size,
                             valueText: "\(Fmt.bytes(r.size)) · \(Fmt.percent(r.size, of: node.size))",
                             color: r.cat.color, action: showDetails ? { model.section = .types } : nil)
                }, labelWidth: 120)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

// MARK: - İçerik listesi

struct ContentsCard: View {
    @EnvironmentObject var model: AppModel
    let node: FolderNode
    var _limit = State<Int>(initialValue: 60)
    var limit: Int { get { _limit.wrappedValue } nonmutating set { _limit.wrappedValue = newValue } }

    var body: some View {
        let entries = node.entries
        let maxSize = Double(entries.first?.size ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardTitle(title: "İçerik", subtitle: "\(Fmt.count(entries.count)) öğe · büyükten küçüğe · klasöre çift tıklayarak gir")
                Spacer()
            }
            HStack {
                Text("AD").frame(maxWidth: .infinity, alignment: .leading)
                Text("PAY").frame(width: 220, alignment: .leading)
                Text("BOYUT").frame(width: 90, alignment: .trailing)
                Text("%").frame(width: 56, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 10)

            Divider().overlay(Theme.line)

            LazyVStack(spacing: 2) {
                ForEach(entries.prefix(limit)) { e in
                    EntryRow(entry: e, total: node.size, maxSize: maxSize)
                }
            }
            if entries.count > limit {
                Button("Daha fazla göster (\(Fmt.count(entries.count - limit)) öğe daha)") { limit += 100 }
                    .buttonStyle(SoftButtonStyle())
                    .frame(maxWidth: .infinity)
            }
        }
        .card()
        .onChange(of: node) { _, _ in limit = 60 }
    }
}

struct EntryRow: View {
    @EnvironmentObject var model: AppModel
    let entry: Entry
    let total: Int64
    let maxSize: Double
    var _hover = State<Bool>(initialValue: false)
    var hover: Bool { get { _hover.wrappedValue } nonmutating set { _hover.wrappedValue = newValue } }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.symbol)
                .font(.system(size: 13))
                .foregroundStyle(entry.iconColor)
                .frame(width: 20)
            Text(entry.name)
                .font(.system(size: 13, weight: entry.folder != nil ? .medium : .regular))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if let local = entry.local {
                CloudBadge(local: local, total: entry.size)
            }
            if entry.folder != nil && hover {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            ProportionBar(fraction: Double(entry.size) / maxSize, color: entry.iconColor.opacity(0.85), height: 6)
                .frame(width: 220)
            Text(Fmt.bytes(entry.size))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            Text(Fmt.percent(entry.size, of: total))
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Theme.accentSoft.opacity(0.7) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) {
            if let n = entry.folder { model.open(n) }
            else if let p = entry.path { AppModel.reveal(p) }
        }
        .contextMenu {
            if let n = entry.folder { Button("İçine Gir") { model.open(n) } }
            if let p = entry.path {
                Button("Finder'da Göster") { AppModel.reveal(p) }
                Button("Aç") { AppModel.openFile(p) }
                Button("Yolu Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(p, forType: .string)
                }
            }
        }
        .help(entry.path ?? entry.name)
    }
}

/// Bulut klasöründeki bir öğenin ne kadarının bu Mac'te olduğunu gösterir.
struct CloudBadge: View {
    let local: Int64
    let total: Int64
    var body: some View {
        let allLocal = total > 0 && local >= total
        HStack(spacing: 3) {
            Image(systemName: allLocal ? "checkmark.circle.fill" : (local > 0 ? "icloud.and.arrow.down" : "icloud"))
            Text(allLocal ? "bu Mac'te" : (local > 0 ? "\(Fmt.bytes(local)) bu Mac'te" : "yalnızca bulutta"))
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(allLocal ? Theme.good : Theme.muted)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(allLocal ? Color(hex: 0xE3F4EA) : Theme.track))
        .fixedSize()
    }
}

struct DriveSkippedNote: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "icloud").foregroundStyle(Theme.accent)
            Text("Google Drive bu taramaya dahil edilmedi; ayrı olarak Google Drive bölümünde gösteriliyor.")
                .font(.system(size: 12)).foregroundStyle(Theme.ink2)
            Spacer()
            Button("Google Drive'a git") { model.section = .drive }.buttonStyle(SoftButtonStyle())
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accentSoft))
    }
}
