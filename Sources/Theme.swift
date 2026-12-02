import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum Theme {
    static let bg = Color(hex: 0xF3F4F7)
    static let sidebar = Color(hex: 0xEDEEF2)
    static let card = Color(hex: 0xFFFFFF)
    static let surface = Color(hex: 0xFCFCFB)
    static let ink = Color(hex: 0x0B0B0B)
    static let ink2 = Color(hex: 0x52514E)
    static let muted = Color(hex: 0x8A8984)
    static let line = Color(hex: 0xE7E7E4)
    static let track = Color(hex: 0xEEEFF2)
    static let accent = Color(hex: 0x2A78D6)
    static let accentSoft = Color(hex: 0xE6F0FC)
    static let danger = Color(hex: 0xD93A3A)
    static let dangerSoft = Color(hex: 0xFDECEC)
    static let good = Color(hex: 0x1A8A4A)
    static let other = Color(hex: 0xBDBCB6)

    /// Kategorik palet — sabit sırada atanır (dosya türleri).
    static let series: [Color] = [
        0x2A78D6, 0xEB6834, 0x1BAF7A, 0xEDA100, 0xE87BA4, 0x008300, 0x6250D6, 0x8B8A85,
    ].map { Color(hex: $0) }

    /// Klasör dağılımı için tek tonlu (mavi) rampa: büyükten küçüğe koyudan açığa.
    static let blueRamp: [Color] = [
        0x104281, 0x184F95, 0x256ABF, 0x3987E5, 0x5598E7, 0x86B6EF, 0xB7D3F6,
    ].map { Color(hex: $0) }
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.card)
                    .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
                    .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View { modifier(CardStyle(padding: padding)) }
}

struct CardTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            if let subtitle {
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var detail: String? = nil
    var symbol: String
    var tint: Color = Theme.accent

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(0.11)))
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                Text(value)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

/// İnce, yuvarlak uçlu oran çubuğu.
struct ProportionBar: View {
    let fraction: Double
    var color: Color = Theme.accent
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(color)
                    .frame(width: max(fraction > 0 ? 3 : 0, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .fixedSize()
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Rectangle())
    }
}

struct SoftButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .fixedSize()
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(configuration.isPressed ? 0.18 : 0.1)))
            .contentShape(Rectangle())
    }
}

/// Yatay çubuk listesi: etiket | çubuk + değer. Üzerine gelince öne çıkar.
struct BarDatum: Identifiable {
    let id: String
    let label: String
    let value: Int64
    let valueText: String
    let color: Color
    var help: String? = nil
    var action: (() -> Void)? = nil
}

struct BarList: View {
    let data: [BarDatum]
    var labelWidth: CGFloat = 150
    var _hovered = State<String?>(initialValue: nil)
    var hovered: String? { get { _hovered.wrappedValue } nonmutating set { _hovered.wrappedValue = newValue } }

    var body: some View {
        let maxV = Double(data.map(\.value).max() ?? 1)
        VStack(spacing: 4) {
            ForEach(data) { d in
                let dim = hovered != nil && hovered != d.id
                HStack(spacing: 10) {
                    Text(d.label)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(width: labelWidth, alignment: .leading)
                    GeometryReader { geo in
                        let avail = max(geo.size.width - 150, 20)
                        HStack(spacing: 8) {
                            UnevenRoundedRectangle(cornerRadii: .init(topLeading: 1, bottomLeading: 1, bottomTrailing: 4, topTrailing: 4))
                                .fill(d.color)
                                .frame(width: max(3, avail * CGFloat(Double(d.value) / max(maxV, 1))), height: 16)
                            Text(d.valueText)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize()
                            Spacer(minLength: 0)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 24)
                }
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovered == d.id ? Theme.accentSoft.opacity(0.7) : .clear))
                .opacity(dim ? 0.45 : 1)
                .contentShape(Rectangle())
                .onHover { h in hovered = h ? d.id : (hovered == d.id ? nil : hovered) }
                .onTapGesture { d.action?() }
                .help(d.help ?? "\(d.label): \(d.valueText)")
                .animation(.easeOut(duration: 0.12), value: hovered)
            }
        }
    }
}
