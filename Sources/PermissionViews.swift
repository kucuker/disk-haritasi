import SwiftUI

/// Tam Disk Erişimi yoksa ne olacağını anlatır ve Ayarlar'ı açar.
struct PermissionBanner: View {
    @EnvironmentObject var model: AppModel
    var inaccessible: Int = 0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: 0xB76E00))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xFFF4DB)))
            VStack(alignment: .leading, spacing: 4) {
                Text(inaccessible > 0
                     ? "\(Fmt.count(inaccessible)) klasöre izin olmadığı için girilemedi"
                     : "İzin sorularından kurtulmak için Tam Disk Erişimi ver")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Tam Disk Erişimi olmadan macOS; Belgeler, Masaüstü, İndirilenler ve diğer uygulamaların verileri için ayrı ayrı izin sorar. Bir kez verirsen hiçbir taramada sorulmaz.")
                    .font(.system(size: 12)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Ayarlar'da listede “Disk Haritası”nı aç. Listede yoksa + düğmesiyle Uygulamalar klasöründen ekle. macOS yeniden başlatmayı önerirse kabul et.")
                    .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Ayarları Aç") { Permissions.openFullDiskAccessSettings() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFFFBF0)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xF1DFB0)))
    }
}

/// Kenar çubuğunda izin durumu.
struct PermissionStatusRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let ok = model.hasFullDiskAccess
        Button {
            if !ok { Permissions.openFullDiskAccessSettings() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: ok ? "checkmark.shield.fill" : "exclamationmark.shield")
                    .foregroundStyle(ok ? Theme.good : Color(hex: 0xB76E00))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tam Disk Erişimi").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(ok ? "Açık · izin sorulmaz" : "Kapalı · açmak için tıkla")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(ok ? "Disk Haritası tüm klasörleri izin sormadan okuyabilir" : "Sistem Ayarları › Gizlilik ve Güvenlik › Tam Disk Erişimi")
    }
}
