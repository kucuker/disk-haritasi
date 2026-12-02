import SwiftUI

struct DriveView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let roots = CloudFolders.googleDriveRoots
        if roots.isEmpty {
            notFound
        } else if model.driveScanning {
            scanning
        } else if let root = model.driveRoot, let node = model.driveCurrent {
            results(root: root, node: node)
        } else {
            intro(account: CloudFolders.accountName(roots[0]))
        }
    }

    // MARK: Durumlar

    private var notFound: some View {
        VStack(spacing: 12) {
            Image(systemName: "icloud.slash").font(.system(size: 40)).foregroundStyle(Theme.muted)
            Text("Google Drive bulunamadı").font(.system(size: 18, weight: .semibold))
            Text("Bu Mac'te Google Drive masaüstü uygulamasının klasörü (~/Library/CloudStorage) yok.")
                .font(.system(size: 13)).foregroundStyle(Theme.ink2)
        }
        .padding(40)
    }

    private func intro(account: String) -> some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Theme.accentSoft).frame(width: 84, height: 84)
                Image(systemName: "icloud.fill").font(.system(size: 36)).foregroundStyle(Theme.accent)
            }
            Text("Google Drive").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink)
            Text(account).font(.system(size: 13)).foregroundStyle(Theme.muted)
            Text("Drive, diskteki taramalardan ayrı tutulur. Burada Drive'daki klasörlerin bulutta ne kadar yer tuttuğunu,\nne kadarının bu Mac'e indirildiğini ve olası kopyaları görürsün.")
                .font(.system(size: 13)).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
            Button { model.scanDrive() } label: { Label("Drive'ı Tara", systemImage: "magnifyingglass") }
                .buttonStyle(PrimaryButtonStyle())
            Label("Yalnızca dosya bilgileri okunur — hiçbir dosya indirilmez.", systemImage: "lock.shield")
                .font(.system(size: 12)).foregroundStyle(Theme.good)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scanning: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text("Google Drive taranıyor…").font(.system(size: 20, weight: .bold))
            StatTile(label: "Bulunan dosya", value: Fmt.count(model.driveScanFiles), symbol: "icloud")
                .frame(width: 280)
            Text("Dosyalar indirilmiyor, yalnızca bilgileri okunuyor.").font(.system(size: 12)).foregroundStyle(Theme.muted)
            Button("Durdur") { model.cancelDriveScan() }.buttonStyle(SoftButtonStyle(tint: Theme.danger))
        }
        .padding(40)
    }

    // MARK: Sonuçlar

    private func results(root: FolderNode, node: FolderNode) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Google Drive").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                        if let r = CloudFolders.driveRoot(containing: root.url.path) {
                            Text(CloudFolders.accountName(r)).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer()
                    Button { model.scanDrive(root.url) } label: { Label("Yeniden Tara", systemImage: "arrow.clockwise") }
                        .buttonStyle(SoftButtonStyle())
                }

                HStack(spacing: 14) {
                    StatTile(label: "Drive'da toplam", value: Fmt.bytes(node.size),
                             detail: "\(Fmt.count(node.fileCount)) dosya", symbol: "icloud.fill")
                    StatTile(label: "Bu Mac'te kaplanan", value: Fmt.bytes(node.localSize),
                             detail: "İndirilmiş / çevrimdışı dosyalar", symbol: "laptopcomputer", tint: Theme.good)
                    StatTile(label: "Yalnızca bulutta", value: Fmt.bytes(node.cloudOnlySize),
                             detail: "\(Fmt.count(node.cloudOnlyCount)) dosya · disk harcamaz", symbol: "icloud", tint: Theme.series[6])
                    StatTile(label: "Olası kopyalar", value: Fmt.bytes(model.driveDupGroups.reduce(0) { $0 + $1.wasted }),
                             detail: "\(Fmt.count(model.driveDupGroups.count)) grup (ad + boyut)", symbol: "doc.on.doc.fill", tint: Theme.series[1])
                }

                localSplit(node)
                Breadcrumb(node: node)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        DonutCard(node: node).frame(minWidth: 540, maxWidth: .infinity)
                        TypeBarsCard(node: node, showDetails: false).frame(minWidth: 400, maxWidth: .infinity)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 18) {
                        DonutCard(node: node)
                        TypeBarsCard(node: node, showDetails: false)
                    }
                }
                ContentsCard(node: node)
                DriveDuplicatesCard()
            }
            .padding(24)
        }
    }

    private func localSplit(_ node: FolderNode) -> some View {
        let total = max(node.size, 1)
        let local = min(node.localSize, node.size)
        let frac = Double(local) / Double(total)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Bu Mac'te mi, bulutta mı?",
                      subtitle: "Bulutta duran dosyalar bu Mac'te yer kaplamaz; açtığında indirilir")
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Rectangle().fill(Theme.good).frame(width: max(3, (geo.size.width - 2) * frac))
                    Rectangle().fill(Color(hex: 0xC9C4F2))
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(height: 18)
            HStack(spacing: 18) {
                legend(Theme.good, "Bu Mac'te", "\(Fmt.bytes(local)) · \(Fmt.percent(local, of: total))")
                legend(Color(hex: 0xC9C4F2), "Yalnızca bulutta", "\(Fmt.bytes(node.size - local)) · \(Fmt.percent(node.size - local, of: total))")
            }
        }
        .card()
    }

    private func legend(_ c: Color, _ t: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 10, height: 10)
            Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
            Text(v).font(.system(size: 12)).foregroundStyle(Theme.ink2).monospacedDigit()
        }
    }
}

// MARK: - Drive olası kopyaları (indirme yapmadan)

struct DriveDuplicatesCard: View {
    @EnvironmentObject var model: AppModel
    var _expanded = State<Set<UUID>>(initialValue: [])
    var expanded: Set<UUID> { get { _expanded.wrappedValue } nonmutating set { _expanded.wrappedValue = newValue } }
    var _limit = State<Int>(initialValue: 50)
    var limit: Int { get { _limit.wrappedValue } nonmutating set { _limit.wrappedValue = newValue } }

    private let sizeOptions: [(String, Int64)] = [
        ("Tümü", 1), ("100 KB+", 100 * 1024), ("1 MB+", 1_048_576), ("10 MB+", 10 * 1_048_576),
    ]

    var body: some View {
        let groups = model.driveDupGroups
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardTitle(title: "Olası kopyalar",
                          subtitle: "Adı (\"(1)\", \"Kopya\", \"Copy of\" ekleri yok sayılarak) ve boyutu birebir aynı olan Drive dosyaları. İçerik okunmaz, indirme yapılmaz.")
                Spacer(minLength: 16)
                Picker("", selection: Binding(get: { model.driveDupMinSize },
                                              set: { model.driveDupMinSize = $0; model.refindDriveDups() })) {
                    ForEach(sizeOptions, id: \.1) { o in Text(o.0).tag(o.1) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 300)
            }
            if groups.isEmpty {
                Text("Olası kopya bulunamadı").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                BarList(data: groups.prefix(8).enumerated().map { i, g in
                    BarDatum(id: g.id.uuidString, label: "\(i + 1). \(g.name)", value: g.wasted,
                             valueText: "\(Fmt.bytes(g.wasted)) · \(g.files.count) kopya", color: g.category.color,
                             help: g.files.map { Fmt.shortPath($0.path) }.joined(separator: "\n"))
                }, labelWidth: 260)
                LazyVStack(spacing: 8) {
                    ForEach(groups.prefix(limit)) { g in row(g) }
                }
                if groups.count > limit {
                    Button("Daha fazla göster (\(Fmt.count(groups.count - limit)) grup daha)") { limit += 100 }
                        .buttonStyle(SoftButtonStyle()).frame(maxWidth: .infinity)
                }
                Label("Drive dosyalarını silmek istersen Finder'da göster ile bulup oradan silebilirsin; silinen dosya Drive'ın çöp kutusuna gider.",
                      systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
        }
        .card()
    }

    private func row(_ g: DuplicateGroup) -> some View {
        let open = expanded.contains(g.id)
        return VStack(spacing: 0) {
            Button {
                if open { expanded.remove(g.id) } else { expanded.insert(g.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Image(systemName: g.category.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 7).fill(g.category.color))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Text("\(g.files.count) kopya · her biri \(Fmt.bytes(g.size))").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(Fmt.bytes(g.wasted)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                }
                .padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Divider().overlay(Theme.line)
                ForEach(g.files) { f in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            Text(Fmt.shortPath(f.folder)).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(Fmt.date(f.modified)).font(.system(size: 11)).foregroundStyle(Theme.ink2)
                        Button { AppModel.reveal(f.path) } label: { Image(systemName: "folder") }
                            .buttonStyle(.plain).foregroundStyle(Theme.accent).help("Finder'da göster")
                    }
                    .padding(.leading, 52).padding(.trailing, 12).padding(.vertical, 6)
                    .help(f.path)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(open ? Theme.surface : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(open ? Theme.accent.opacity(0.35) : Theme.line))
    }
}
