import SwiftUI
import AppKit

struct CleanupView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var cleanup: CleanupModel
    var _confirm = State<Bool>(initialValue: false)
    var confirm: Bool { get { _confirm.wrappedValue } nonmutating set { _confirm.wrappedValue = newValue } }
    var _confirmTrash = State<Bool>(initialValue: false)
    var confirmTrash: Bool { get { _confirmTrash.wrappedValue } nonmutating set { _confirmTrash.wrappedValue = newValue } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                DiskSummaryCard()
                if cleanup.running {
                    progress(cleanup.progressText.isEmpty ? "Temizleniyor…" : cleanup.progressText)
                } else if cleanup.analyzing {
                    progress("Temizlenebilecek dosyalar aranıyor…")
                }
                if let r = cleanup.lastResult { resultBanner(r) }
                if cleanup.analyzedAt != nil && !cleanup.analyzing {
                    stats
                    ForEach(CleanupGroup.allCases) { g in groupCard(g) }
                    actionBar
                }
                untouchedCard
            }
            .padding(24)
        }
        .onAppear { if cleanup.analyzedAt == nil { cleanup.analyze() } }
        .confirmationDialog("Seçilen \(cleanup.selected.count) öğe temizlensin mi?", isPresented: _confirm.projectedValue, titleVisibility: .visible) {
            Button("Temizle (\(Fmt.bytes(cleanup.selectedSize)))", role: .destructive) { cleanup.run(cleanup.selected) }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .confirmationDialog("Çöp Sepeti kalıcı olarak boşaltılsın mı?", isPresented: _confirmTrash.projectedValue, titleVisibility: .visible) {
            Button("Çöp Sepeti'ni Boşalt", role: .destructive) { cleanup.emptyTrashNow() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Çöp Sepeti'ndeki her şey kalıcı olarak silinir ve geri alınamaz.")
        }
    }

    private var confirmMessage: String {
        let sel = cleanup.selected
        var parts: [String] = []
        let trash = sel.filter { if case .trash = $0.action { return true }; return false }
        let cmds = sel.filter { if case .command = $0.action { return true }; return false }
        let empty = sel.contains { if case .emptyTrash = $0.action { return true }; return false }
        if !trash.isEmpty {
            parts.append("\(trash.count) öğe (\(Fmt.bytes(trash.reduce(0) { $0 + $1.size }))) Çöp Sepeti'ne taşınacak; oradan geri alınabilir.")
        }
        if !cmds.isEmpty {
            parts.append("\(cmds.map(\.title).joined(separator: ", ")) aracın kendi komutuyla temizlenecek (\(Fmt.bytes(cmds.reduce(0) { $0 + $1.size }))); gerektiğinde yeniden indirilir.")
        }
        if empty { parts.append("Son olarak Çöp Sepeti kalıcı olarak boşaltılacak — bu adım geri alınamaz.") }
        parts.append("Sistem dosyalarına dokunulmaz; yapılan her işlem kayıt dosyasına yazılır.")
        return parts.joined(separator: "\n\n")
    }

    // MARK: Parçalar

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Temizlik").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                Text("Yalnızca yeniden oluşturulabilen dosyalar önerilir. Sistem dosyalarına dokunulmaz, yönetici şifresi istenmez.")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink2)
            }
            Spacer()
            Button { NSWorkspace.shared.open(CleanupRunner.logURL) } label: { Label("Kayıt", systemImage: "list.bullet.rectangle") }
                .buttonStyle(SoftButtonStyle(tint: Theme.ink2))
                .help("Yapılan temizliklerin kaydı")
            Button { cleanup.analyze() } label: { Label(cleanup.analyzedAt == nil ? "Analiz Et" : "Yeniden Analiz Et", systemImage: "arrow.clockwise") }
                .buttonStyle(SoftButtonStyle())
                .disabled(cleanup.analyzing || cleanup.running)
        }
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.ink2)
            Spacer()
        }
        .card()
    }

    private var stats: some View {
        HStack(spacing: 14) {
            StatTile(label: "Güvenle temizlenebilir", value: Fmt.bytes(cleanup.total(.safe)),
                     detail: "\(cleanup.items.filter { $0.group == .safe }.count) öğe", symbol: "checkmark.seal.fill", tint: Theme.good)
            StatTile(label: "Gözden geçirilecek", value: Fmt.bytes(cleanup.total(.review)),
                     detail: "\(cleanup.items.filter { $0.group == .review }.count) öğe", symbol: "eye.fill", tint: Color(hex: 0xB76E00))
            StatTile(label: "Seçili", value: Fmt.bytes(cleanup.selectedSize),
                     detail: "\(cleanup.selected.count) öğe", symbol: "sparkles", tint: Theme.accent)
            StatTile(label: "Boş alan", value: model.diskSummary.map { Fmt.bytes($0.free) } ?? "—",
                     detail: model.diskSummary.map { "\(Fmt.bytes($0.total)) diskte" }, symbol: "internaldrive", tint: Theme.series[6])
        }
    }

    private func groupCard(_ g: CleanupGroup) -> some View {
        let rows = cleanup.items.filter { $0.group == g }
        let maxS = Double(rows.map(\.size).max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardTitle(title: g.title, subtitle: g.subtitle)
                Spacer(minLength: 16)
                if !rows.isEmpty {
                    Button("Tümünü seç") { cleanup.setAll(g, true) }.buttonStyle(SoftButtonStyle())
                    Button("Hiçbiri") { cleanup.setAll(g, false) }.buttonStyle(SoftButtonStyle(tint: Theme.ink2))
                }
            }
            if rows.isEmpty {
                Text("Bu grupta temizlenecek bir şey bulunamadı").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 40)
            } else {
                VStack(spacing: 2) {
                    ForEach(rows) { item in CleanupRow(item: item, fraction: Double(item.size) / maxS) }
                }
            }
        }
        .card()
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Seçili: \(cleanup.selected.count) öğe · \(Fmt.bytes(cleanup.selectedSize))")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Dosyalar önce Çöp Sepeti'ne taşınır; yer açmak için ardından Çöp Sepeti'ni boşaltabilirsin.")
                    .font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button { confirm = true } label: { Label("Seçilenleri Temizle", systemImage: "sparkles") }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(cleanup.selected.isEmpty || cleanup.running)
                .opacity(cleanup.selected.isEmpty ? 0.45 : 1)
        }
        .card()
    }

    private func resultBanner(_ r: CleanupResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: r.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(r.failures.isEmpty ? Theme.good : Color(hex: 0xB76E00))
                Text(resultText(r)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer()
                if r.movedToTrash > 0 {
                    Button { confirmTrash = true } label: { Label("Çöp Sepeti'ni Boşalt", systemImage: "trash") }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.danger))
                }
            }
            ForEach(r.failures.prefix(5), id: \.self) { f in
                Text("• " + f).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.middle)
            }
            if r.failures.count > 5 {
                Text("… ve \(r.failures.count - 5) hata daha (Kayıt'ta)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(r.failures.isEmpty ? Color(hex: 0xEAF6EF) : Color(hex: 0xFFFBF0)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(r.failures.isEmpty ? Color(hex: 0xBFE3CC) : Color(hex: 0xF1DFB0)))
    }

    private func resultText(_ r: CleanupResult) -> String {
        var s: [String] = []
        if r.movedToTrash > 0 { s.append("\(Fmt.bytes(r.movedToTrash)) Çöp Sepeti'ne taşındı (yer açmak için boşalt)") }
        if r.deleted > 0 { s.append("\(Fmt.bytes(r.deleted)) yer açıldı") }
        if s.isEmpty { s.append("Temizlenecek bir şey işlenmedi") }
        return s.joined(separator: " · ")
    }

    private var untouchedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Asla dokunulmayanlar", subtitle: "Bunlar macOS tarafından yönetilir ya da korunur")
            ForEach(untouched, id: \.0) { t in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.0).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
                        Text(t.1).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .card()
    }

    private let untouched: [(String, String)] = [
        ("/System, /usr, /bin, /sbin, /var", "Sistem Bütünlüğü Koruması (SIP) altında; yalnızca Apple'ın imzalı süreçleri değiştirebilir."),
        ("Preboot, Recovery, Update, VM birimleri", "macOS yönetir. Preboot'ta macOS'un kendi sistem kitaplıkları durur; elle silinirse Mac açılmayabilir. Yalnızca indirilmiş bir güncelleme varken geçici olarak büyür."),
        ("macOS güncelleme anlık görüntüleri", "Güncellemeler için macOS'un tuttuğu kayıtlar; kendisi siler."),
        ("/Library/Caches ve /private/var/folders", "Sistem genelindeki önbellekler; Apple yalnızca sorun giderirken güvenli modla temizlenmesini öneriyor."),
        ("Uygulama veri kapları (Containers) ve ayarlar", "Uygulamaların belgeleri ve ayarları burada; silinirse veri kaybı olur."),
        ("Google Drive ve iCloud klasörleri", "Buradan silinen dosya buluttan da silinir."),
    ]
}

struct CleanupRow: View {
    @EnvironmentObject var cleanup: CleanupModel
    let item: CleanupItem
    let fraction: Double
    var _hover = State<Bool>(initialValue: false)
    var hover: Bool { get { _hover.wrappedValue } nonmutating set { _hover.wrappedValue = newValue } }

    var body: some View {
        let blocked = item.blocked != nil
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { item.selected && !blocked }, set: { _ in cleanup.toggle(item.id) }))
                .toggleStyle(.checkbox).labelsHidden().disabled(blocked)
            Image(systemName: item.symbol).font(.system(size: 13)).foregroundStyle(Theme.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13, weight: .medium)).foregroundStyle(blocked ? Theme.muted : Theme.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(item.detail).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                if let b = item.blocked {
                    Label(b, systemImage: "app.badge.checkmark").font(.system(size: 11)).foregroundStyle(Color(hex: 0xB76E00))
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Image(systemName: item.method.symbol)
                Text(item.method.label)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(item.method.symbol == "exclamationmark.triangle" ? Theme.danger : Theme.ink2)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(item.method.symbol == "exclamationmark.triangle" ? Theme.dangerSoft : Theme.track))
            .fixedSize()
            ProportionBar(fraction: fraction, color: Theme.accent.opacity(0.8)).frame(width: 140)
            Text(Fmt.bytes(item.size)).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Theme.accentSoft.opacity(0.6) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { cleanup.toggle(item.id) }
        .contextMenu {
            if case .trash(let urls) = item.action, let u = urls.first {
                Button("Finder'da Göster") { AppModel.reveal(u.path) }
            }
        }
        .opacity(blocked ? 0.7 : 1)
    }
}
