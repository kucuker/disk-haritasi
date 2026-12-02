import SwiftUI
import AppKit

@main
struct DiskHaritasiApp: App {
    @StateObject private var model = AppModel()

    init() {
        NSApplication.shared.appearance = NSAppearance(named: .aqua) // her zaman açık tema
    }

    var body: some Scene {
        WindowGroup("Disk Haritası") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.cleanup)
                .preferredColorScheme(.light)
                .frame(minWidth: 1040, minHeight: 680)
        }
        .defaultSize(width: 1320, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Klasör Seç ve Tara…") { model.chooseFolder() }
                    .keyboardShortcut("o")
                Button("Yeniden Tara") { model.rescan() }
                    .keyboardShortcut("r")
                    .disabled(model.root == nil)
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            ZStack {
                Theme.bg.ignoresSafeArea()
                if model.section == .drive {
                    DriveView()
                } else if model.section == .cleanup {
                    CleanupView()
                } else if model.isScanning {
                    ScanningView()
                } else if model.root == nil && model.isLoadingSnapshot {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Son tarama yükleniyor…").font(.system(size: 13)).foregroundStyle(Theme.ink2)
                    }
                } else if model.isScanning {
                    ScanningView()
                } else if model.root == nil {
                    WelcomeView()
                } else {
                    switch model.section {
                    case .overview: OverviewView()
                    case .types: TypesView()
                    case .largest: LargestView()
                    case .duplicates: DuplicatesView()
                    case .drive: DriveView()
                    case .cleanup: CleanupView()
                    }
                }
            }
        }
        .onAppear {
            // Komut satırından: DiskHaritasi --scan <yol> [--section duplicates] [--find-dups]
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "--section"), i + 1 < a.count, let s = AppSection(rawValue: a[i + 1]) { model.section = s }
            if let i = a.firstIndex(of: "--scan"), i + 1 < a.count { model.scan(URL(fileURLWithPath: a[i + 1])) }
            if let i = a.firstIndex(of: "--probe-access"), i + 1 < a.count {
                // Tanılama: erişim denemelerini dosyaya yaz ve çık.
                let lines = Permissions.probe().map { "\($0.2 ? "OKUNDU " : ($0.1 ? "REDDEDİLDİ" : "YOK    ")) \($0.0) \($0.3)" }
                try? (lines.joined(separator: "\n") + "\nSONUÇ: \(Permissions.hasFullDiskAccess() ? "Tam Disk Erişimi VAR" : "Tam Disk Erişimi YOK")\n")
                    .write(toFile: a[i + 1], atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
            if let i = a.firstIndex(of: "--snapshot"), i + 1 < a.count {
                let out = a[i + 1]
                let delay = a.firstIndex(of: "--delay").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? 7
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    let wins = NSApp.windows.filter { $0.isVisible }.sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
                    guard let v = wins.first?.contentView,
                          let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                }
            }
            if a.contains("--find-dups") {
                Task { while model.isScanning || model.root == nil { try? await Task.sleep(nanoseconds: 200_000_000) }
                       model.findDuplicates() }
            }
        }
        .confirmationDialog("Bu tarama macOS'tan birçok izin sorusu açabilir",
                            isPresented: Binding(get: { model.pendingScan != nil }, set: { if !$0 { model.pendingScan = nil } }),
                            titleVisibility: .visible) {
            Button("Tam Disk Erişimi Ver") { Permissions.openFullDiskAccessSettings(); model.pendingScan = nil }
            Button("Yine de Tara") {
                if let u = model.pendingScan { model.pendingScan = nil; model.scan(u, force: true) }
            }
            Button("Vazgeç", role: .cancel) { model.pendingScan = nil }
        } message: {
            Text("Bu klasörün içinde Belgeler, Masaüstü, İndirilenler ve diğer uygulamaların verileri var; macOS her biri için ayrı izin sorar. Disk Haritası'na bir kez Tam Disk Erişimi verirsen hiçbiri bir daha sorulmaz.")
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.root != nil && !model.isScanning {
                    Button { model.rescan() } label: { Label("Yeniden Tara", systemImage: "arrow.clockwise") }
                        .help("Yeniden tara (⌘R)")
                }
                Button { model.chooseFolder() } label: { Label("Klasör Seç", systemImage: "folder.badge.plus") }
                    .help("Klasör seç ve tara (⌘O)")
            }
        }
    }
}

// MARK: - Kenar çubuğu

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppGlyph().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Disk Haritası").font(.system(size: 15, weight: .bold))
                    Text("Alan & kopya analizi").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)

            List(selection: Binding(get: { model.section }, set: { if let s = $0 { model.section = s } })) {
                SwiftUI.Section("Görünümler") {
                    ForEach(AppSection.allCases) { s in
                        Label {
                            HStack {
                                Text(s.title)
                                Spacer()
                                if s == .duplicates && !model.dupGroups.isEmpty {
                                    Text(Fmt.count(model.dupGroups.count))
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(Theme.accentSoft))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        } icon: { Image(systemName: s.symbol) }
                        .tag(s)
                    }
                }
                if !model.recents.isEmpty {
                    SwiftUI.Section("Son taramalar") {
                        ForEach(model.recents, id: \.self) { p in
                            Button {
                                model.scan(URL(fileURLWithPath: p))
                            } label: {
                                Label {
                                    Text(p == "/" ? "Macintosh HD" : (p as NSString).lastPathComponent)
                                        .lineLimit(1)
                                } icon: { Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.muted) }
                            }
                            .buttonStyle(.plain)
                            .help(p)
                            .disabled(model.isScanning)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .disabled(model.root == nil && !model.isScanning ? false : false)

            PermissionStatusRow().padding(.horizontal, 12)
            if let v = model.volume {
                VolumeCard(volume: v).padding(12)
            } else {
                Spacer().frame(height: 12)
            }
        }
        .background(Theme.sidebar)
    }
}

struct VolumeCard: View {
    let volume: VolumeInfo
    var body: some View {
        let frac = volume.total > 0 ? Double(volume.used) / Double(volume.total) : 0
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "internaldrive").foregroundStyle(Theme.ink2)
                Text(volume.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(Fmt.percent(volume.used, of: volume.total)).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
            }
            ProportionBar(fraction: frac, color: frac > 0.9 ? Theme.danger : Theme.accent, height: 6)
            Text("\(Fmt.bytes(volume.available)) boş · \(Fmt.bytes(volume.total)) toplam")
                .font(.system(size: 11)).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
    }
}

struct AppGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x3987E5), Color(hex: 0x184F95)], startPoint: .top, endPoint: .bottom))
            Circle().trim(from: 0, to: 0.62)
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(7)
            Circle().trim(from: 0.68, to: 0.94)
                .stroke(Color(hex: 0xEDA100), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(7)
        }
    }
}

// MARK: - Karşılama

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel

    struct Place: Identifiable { let title: String; let symbol: String; let path: String; var id: String { path } }

    var places: [Place] {
        let home = NSHomeDirectory()
        return [
            Place(title: "Ana Klasör", symbol: "house", path: home),
            Place(title: "Belgeler", symbol: "doc.text", path: home + "/Documents"),
            Place(title: "İndirilenler", symbol: "arrow.down.circle", path: home + "/Downloads"),
            Place(title: "Masaüstü", symbol: "menubar.dock.rectangle", path: home + "/Desktop"),
            Place(title: "Uygulamalar", symbol: "square.grid.3x3", path: "/Applications"),
            Place(title: "Kitaplık", symbol: "books.vertical", path: home + "/Library"),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    AppGlyph().frame(width: 76, height: 76)
                    Text("Diskinde yer kaplayanları gör")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("Bir klasör seç; klasörlerin ne kadar yer tuttuğunu grafiklerle göster,\naynı dosyanın birden fazla kopyasını bul ve listele.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.center)
                    Button { model.chooseFolder() } label: {
                        Label("Klasör Seç ve Tara", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
                }
                .padding(.top, 50)

                if !model.hasFullDiskAccess {
                    PermissionBanner().frame(maxWidth: 640)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Hızlı başlangıç").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink2)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                        ForEach(places) { p in
                            Button { model.scan(URL(fileURLWithPath: p.path)) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: p.symbol)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .frame(width: 34, height: 34)
                                        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accentSoft))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(p.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                                        Text(Fmt.shortPath(p.path)).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .card(padding: 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 640)

            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Tarama ilerlemesi

struct ScanningView: View {
    @EnvironmentObject var model: AppModel
    var _spin = State<Bool>(initialValue: false)
    var spin: Bool { get { _spin.wrappedValue } nonmutating set { _spin.wrappedValue = newValue } }

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().stroke(Theme.track, lineWidth: 8)
                Circle().trim(from: 0, to: 0.28)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: spin)
                Image(systemName: "magnifyingglass").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            .frame(width: 84, height: 84)
            .onAppear { spin = true }

            Text("Taranıyor…").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)

            HStack(spacing: 14) {
                StatTile(label: "Bulunan dosya", value: Fmt.count(model.scanFiles), symbol: "doc")
                StatTile(label: "Toplam boyut", value: Fmt.bytes(model.scanBytes), symbol: "externaldrive", tint: Theme.series[2])
            }
            .frame(maxWidth: 520)

            Text(Fmt.shortPath(model.scanPath))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 560)

            Button("Durdur") { model.cancelScan() }
                .buttonStyle(SoftButtonStyle(tint: Theme.danger))
        }
        .padding(40)
    }
}
