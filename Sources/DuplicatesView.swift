import SwiftUI
import Charts
import AppKit

struct DuplicatesView: View {
    @EnvironmentObject var model: AppModel
    var _confirmTrash = State<Bool>(initialValue: false)
    var confirmTrash: Bool { get { _confirmTrash.wrappedValue } nonmutating set { _confirmTrash.wrappedValue = newValue } }
    var _resultMessage = State<String?>(initialValue: nil)
    var resultMessage: String? { get { _resultMessage.wrappedValue } nonmutating set { _resultMessage.wrappedValue = newValue } }
    var _expanded = State<Set<UUID>>(initialValue: [])
    var expanded: Set<UUID> { get { _expanded.wrappedValue } nonmutating set { _expanded.wrappedValue = newValue } }
    var _limit = State<Int>(initialValue: 80)
    var limit: Int { get { _limit.wrappedValue } nonmutating set { _limit.wrappedValue = newValue } }

    private let sizeOptions: [(String, Int64)] = [
        ("Tümü", 1), ("100 KB+", 100 * 1024), ("1 MB+", 1_048_576), ("10 MB+", 10 * 1_048_576), ("100 MB+", 100 * 1_048_576),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                controls
                if model.isFindingDups {
                    progressCard
                } else if model.dupSearched {
                    if model.dupGroups.isEmpty {
                        emptyCard
                    } else {
                        stats
                        chartCard
                        groupsCard
                    }
                }
            }
            .padding(24)
        }
        .confirmationDialog("Seçilen \(model.dupSelection.count) dosya Çöp Sepeti'ne taşınsın mı?",
                            isPresented: _confirmTrash.projectedValue, titleVisibility: .visible) {
            Button("Çöp Sepeti'ne Taşı (\(Fmt.bytes(model.selectedBytes)))", role: .destructive) {
                let r = model.trashSelected()
                resultMessage = r.failed == 0
                    ? "\(r.moved) dosya Çöp Sepeti'ne taşındı. Gerekirse Çöp Sepeti'nden geri alabilirsin."
                    : "\(r.moved) dosya taşındı, \(r.failed) dosya taşınamadı (izin gerekebilir)."
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Dosyalar kalıcı olarak silinmez; Çöp Sepeti'nden geri alınabilir. Her gruptan en az bir kopya her zaman korunur.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Kopya Dosyalar").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
            Text("İçeriği birebir aynı olan dosyalar (adları farklı olsa bile) SHA-256 ile doğrulanarak bulunur.")
                .font(.system(size: 13)).foregroundStyle(Theme.ink2)
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("En küçük dosya boyutu").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                Picker("", selection: $model.dupMinSize) {
                    ForEach(sizeOptions, id: \.1) { o in Text(o.0).tag(o.1) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 380)
                .disabled(model.isFindingDups)
            }
            Spacer()
            if model.isFindingDups {
                Button("Durdur") { model.cancelDuplicates() }.buttonStyle(SoftButtonStyle(tint: Theme.danger))
            } else {
                Button { resultMessage = nil; limit = 80; model.findDuplicates() } label: {
                    Label(model.dupSearched ? "Yeniden Ara" : "Kopyaları Bul", systemImage: "sparkle.magnifyingglass")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.root == nil)
            }
        }
        .card()
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ProgressView().controlSize(.small)
                Text(model.dupPhase).font(.system(size: 13)).foregroundStyle(Theme.ink2)
                Spacer()
                Text("%\(Int(model.dupProgress * 100))").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            ProportionBar(fraction: model.dupProgress, color: Theme.accent, height: 8)
        }
        .card()
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 36)).foregroundStyle(Theme.good)
            Text("Kopya dosya bulunamadı").font(.system(size: 16, weight: .semibold))
            Text("Seçilen boyut sınırının üzerinde aynı içeriğe sahip dosya yok.").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .card()
    }

    private var stats: some View {
        let extra = model.dupExtraCount
        return HStack(spacing: 14) {
            StatTile(label: "Kopya grubu", value: Fmt.count(model.dupGroups.count), detail: "Aynı içerikli dosya kümesi", symbol: "square.stack.3d.up.fill")
            StatTile(label: "Fazladan kopya", value: Fmt.count(extra), detail: "Orijinaller hariç", symbol: "doc.on.doc.fill", tint: Theme.series[1])
            StatTile(label: "Boşa giden alan", value: Fmt.bytes(model.totalWasted), detail: "Kopyalar silinirse kazanılır", symbol: "externaldrive.badge.minus", tint: Theme.danger)
            StatTile(label: "Seçili", value: Fmt.bytes(model.selectedBytes), detail: "\(Fmt.count(model.dupSelection.count)) dosya", symbol: "checkmark.circle.fill", tint: Theme.good)
        }
    }

    private var chartCard: some View {
        let top = Array(model.dupGroups.prefix(10))
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "En çok yer israf eden kopyalar", subtitle: "Fazladan kopyaların kapladığı alan")
            BarList(data: top.enumerated().map { i, g in
                BarDatum(id: g.id.uuidString, label: "\(i + 1). \(g.name)", value: g.wasted,
                         valueText: "\(Fmt.bytes(g.wasted)) · \(g.files.count) kopya",
                         color: g.category.color,
                         help: g.files.map { Fmt.shortPath($0.path) }.joined(separator: "\n"))
            }, labelWidth: 260)
            CategoryLegend()
        }
        .card()
    }

    private var groupsCard: some View {
        let groups = model.filteredGroups
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CardTitle(title: "Kopya listesi", subtitle: "\(Fmt.count(groups.count)) grup · boşa giden alana göre sıralı")
                Spacer()
                SearchField(text: $model.dupFilter, prompt: "Ad veya klasör ara")
            }
            HStack(spacing: 8) {
                Button { model.smartSelect() } label: { Label("Akıllı seç (en eskiyi koru)", systemImage: "wand.and.stars") }
                    .buttonStyle(SoftButtonStyle())
                    .help("Her grupta en eski tarihli dosyayı bırakır, diğer kopyaları seçer")
                Button { model.dupSelection = [] } label: { Label("Seçimi temizle", systemImage: "xmark") }
                    .buttonStyle(SoftButtonStyle(tint: Theme.ink2))
                    .disabled(model.dupSelection.isEmpty)
                Button { expanded = Set(groups.prefix(limit).map(\.id)) } label: { Label("Tümünü aç", systemImage: "chevron.down") }
                    .buttonStyle(SoftButtonStyle(tint: Theme.ink2))
                Spacer()
                Button { confirmTrash = true } label: {
                    Label("Seçilenleri Çöpe Taşı (\(Fmt.count(model.dupSelection.count)))", systemImage: "trash")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.danger))
                .disabled(model.dupSelection.isEmpty)
                .opacity(model.dupSelection.isEmpty ? 0.45 : 1)
            }
            if let msg = resultMessage {
                Label(msg, systemImage: "info.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(Theme.ink2)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.accentSoft))
            }
            LazyVStack(spacing: 8) {
                ForEach(groups.prefix(limit)) { g in
                    GroupRow(group: g, isOpen: Binding(
                        get: { expanded.contains(g.id) },
                        set: { if $0 { expanded.insert(g.id) } else { expanded.remove(g.id) } }))
                }
            }
            if groups.count > limit {
                Button("Daha fazla göster (\(Fmt.count(groups.count - limit)) grup daha)") { limit += 100 }
                    .buttonStyle(SoftButtonStyle()).frame(maxWidth: .infinity)
            }
        }
        .card()
    }
}

struct GroupRow: View {
    @EnvironmentObject var model: AppModel
    let group: DuplicateGroup
    @Binding var isOpen: Bool
    var _hover = State<Bool>(initialValue: false)
    var hover: Bool { get { _hover.wrappedValue } nonmutating set { _hover.wrappedValue = newValue } }

    var body: some View {
        let selectedCount = group.files.filter { model.dupSelection.contains($0.path) }.count
        VStack(spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.15)) { isOpen.toggle() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                    Image(systemName: group.category.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(group.category.color))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Text("\(group.files.count) kopya · her biri \(Fmt.bytes(group.size))\(differentNames ? " · farklı adlarla" : "")")
                            .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    if selectedCount > 0 {
                        Text("\(selectedCount) seçili")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.dangerSoft))
                            .foregroundStyle(Theme.danger)
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Fmt.bytes(group.wasted)).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                        Text("boşa").font(.system(size: 10)).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                Divider().overlay(Theme.line)
                VStack(spacing: 0) {
                    ForEach(Array(group.files.enumerated()), id: \.element.path) { i, f in
                        DupFileRow(file: f, isOriginal: i == 0)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(hover || isOpen ? Theme.surface : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOpen ? Theme.accent.opacity(0.35) : Theme.line))
        .onHover { hover = $0 }
    }

    private var differentNames: Bool { Set(group.files.map(\.name)).count > 1 }
}

struct DupFileRow: View {
    @EnvironmentObject var model: AppModel
    let file: DupFile
    let isOriginal: Bool
    var _hover = State<Bool>(initialValue: false)
    var hover: Bool { get { _hover.wrappedValue } nonmutating set { _hover.wrappedValue = newValue } }

    var body: some View {
        let checked = model.dupSelection.contains(file.path)
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { checked }, set: { _ in model.toggle(file.path) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(file.name).font(.system(size: 12, weight: .medium)).foregroundStyle(checked ? Theme.muted : Theme.ink)
                        .strikethrough(checked, color: Theme.danger)
                        .lineLimit(1).truncationMode(.middle)
                    if isOriginal {
                        Text("en eski")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color(hex: 0xE3F4EA)))
                            .foregroundStyle(Theme.good)
                    }
                }
                Text(Fmt.shortPath(file.folder)).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(Fmt.date(file.modified)).font(.system(size: 11)).foregroundStyle(Theme.ink2).monospacedDigit()
            Button { AppModel.openFile(file.path) } label: { Image(systemName: "eye") }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).help("Aç")
            Button { AppModel.reveal(file.path) } label: { Image(systemName: "folder") }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).help("Finder'da göster")
        }
        .padding(.leading, 40).padding(.trailing, 12).padding(.vertical, 6)
        .background(hover ? Theme.accentSoft.opacity(0.6) : .clear)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button("Finder'da Göster") { AppModel.reveal(file.path) }
            Button("Aç") { AppModel.openFile(file.path) }
            Button("Yolu Kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            }
        }
        .help(file.path)
    }
}
