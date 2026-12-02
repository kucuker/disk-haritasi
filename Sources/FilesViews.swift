import SwiftUI
import Charts
import AppKit

// MARK: - Dosya türleri

struct TypesView: View {
    @EnvironmentObject var model: AppModel
    var _selected = State<FileCategory>(initialValue: .videos)
    var selected: FileCategory { get { _selected.wrappedValue } nonmutating set { _selected.wrappedValue = newValue } }
    var topFiles: [ScannedFile] { model.typeIndex?.top[selected.rawValue] ?? [] }
    var counts: [Int] { model.typeIndex?.counts ?? Array(repeating: 0, count: FileCategory.allCases.count) }
    var _picked = State<Bool>(initialValue: false)
    var picked: Bool { get { _picked.wrappedValue } nonmutating set { _picked.wrappedValue = newValue } }

    var body: some View {
        if let root = model.root {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Dosya Türleri").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                    Text("\(root.name) klasöründeki \(Fmt.bytes(root.size)) alanın türlere göre dağılımı")
                        .font(.system(size: 13)).foregroundStyle(Theme.ink2)

                    // Yığılmış tek çubuk: bütünün parçaları
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: "Alan dağılımı")
                        GeometryReader { geo in
                            HStack(spacing: 2) {
                                ForEach(FileCategory.allCases) { c in
                                    let v = root.categorySizes[c.rawValue]
                                    if v > 0 {
                                        Rectangle().fill(c.color)
                                            .frame(width: max(2, (geo.size.width - 16) * CGFloat(v) / CGFloat(max(root.size, 1))))
                                            .help("\(c.title): \(Fmt.bytes(v))")
                                            .onTapGesture { select(c) }
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .frame(height: 22)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                            ForEach(FileCategory.allCases) { c in
                                categoryTile(c, root: root)
                            }
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: selected.symbol).foregroundStyle(selected.color)
                            CardTitle(title: "En büyük \(selected.title.lowercased())",
                                      subtitle: "\(Fmt.count(counts[selected.rawValue])) dosya · ilk \(topFiles.count) gösteriliyor")
                        }
                        if model.typeIndex == nil {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Hazırlanıyor…").foregroundStyle(Theme.muted) }
                                .frame(maxWidth: .infinity, minHeight: 80)
                        } else if topFiles.isEmpty {
                            Text("Bu türde dosya bulunamadı").foregroundStyle(Theme.muted).frame(maxWidth: .infinity, minHeight: 80)
                        } else {
                            let maxS = Double(topFiles.first?.size ?? 1)
                            LazyVStack(spacing: 2) {
                                ForEach(topFiles, id: \.path) { f in
                                    FileRow(path: f.path, size: f.size, fraction: Double(f.size) / maxS, color: selected.color)
                                }
                            }
                        }
                    }
                    .card()
                }
                .padding(24)
            }
            .onAppear { if !picked { picked = true; pickDefault(root) } }
        }
    }

    private func categoryTile(_ c: FileCategory, root: FolderNode) -> some View {
        let v = root.categorySizes[c.rawValue]
        let isSel = c == selected
        return Button { select(c) } label: {
            HStack(spacing: 10) {
                Image(systemName: c.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(c.color))
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                    Text(Fmt.bytes(v)).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(Theme.ink).monospacedDigit()
                }
                Spacer()
                Text(Fmt.percent(v, of: root.size)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(isSel ? Theme.accentSoft : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isSel ? Theme.accent.opacity(0.5) : Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pickDefault(_ root: FolderNode) {
        let best = FileCategory.allCases.max { root.categorySizes[$0.rawValue] < root.categorySizes[$1.rawValue] } ?? .other
        select(best)
    }

    private func select(_ c: FileCategory) { selected = c }
}

// MARK: - Ortak dosya satırı

struct FileRow: View {
    let path: String
    let size: Int64
    let fraction: Double
    let color: Color
    var _hover = State<Bool>(initialValue: false)
    var hover: Bool { get { _hover.wrappedValue } nonmutating set { _hover.wrappedValue = newValue } }

    var body: some View {
        let name = (path as NSString).lastPathComponent
        let folder = Fmt.shortPath((path as NSString).deletingLastPathComponent)
        HStack(spacing: 10) {
            Image(systemName: FileCategory.classify(path: path).symbol)
                .foregroundStyle(color).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                Text(folder).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            ProportionBar(fraction: fraction, color: color.opacity(0.85)).frame(width: 180)
            Text(Fmt.bytes(size)).font(.system(size: 12, weight: .medium)).monospacedDigit().frame(width: 84, alignment: .trailing)
            Button { AppModel.reveal(path) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).opacity(hover ? 1 : 0.35)
                .help("Finder'da göster")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Theme.accentSoft.opacity(0.7) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { AppModel.reveal(path) }
        .contextMenu {
            Button("Finder'da Göster") { AppModel.reveal(path) }
            Button("Aç") { AppModel.openFile(path) }
            Button("Yolu Kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
            }
        }
        .help(path)
    }
}

// MARK: - En büyük dosyalar

struct LargestView: View {
    @EnvironmentObject var model: AppModel
    var _query = State<String>(initialValue: "")
    var query: String { get { _query.wrappedValue } nonmutating set { _query.wrappedValue = newValue } }

    var body: some View {
        let files = model.largestFiles.filter { query.isEmpty || $0.path.localizedCaseInsensitiveContains(query) }
        let top10 = Array(model.largestFiles.prefix(10))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("En Büyük Dosyalar").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "İlk 10", subtitle: "Taranan klasördeki en büyük dosyalar")
                    BarList(data: top10.enumerated().map { i, f in
                        BarDatum(id: f.path, label: "\(i + 1). \((f.path as NSString).lastPathComponent)", value: f.size,
                                 valueText: Fmt.bytes(f.size),
                                 color: FileCategory.classify(path: f.path).color,
                                 help: f.path, action: { AppModel.reveal(f.path) })
                    }, labelWidth: 260)
                    CategoryLegend()
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CardTitle(title: "Liste", subtitle: "En büyük \(model.largestFiles.count) dosya")
                        Spacer()
                        SearchField(text: _query.projectedValue, prompt: "Ad veya yol ara")
                    }
                    let maxS = Double(model.largestFiles.first?.size ?? 1)
                    LazyVStack(spacing: 2) {
                        ForEach(files, id: \.path) { f in
                            FileRow(path: f.path, size: f.size, fraction: Double(f.size) / maxS,
                                    color: FileCategory.classify(path: f.path).color)
                        }
                    }
                }
                .card()
            }
            .padding(24)
        }
    }
}

struct CategoryLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach(FileCategory.allCases) { c in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(c.color).frame(width: 9, height: 9)
                    Text(c.title).font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
            }
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(width: 240)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
    }
}
