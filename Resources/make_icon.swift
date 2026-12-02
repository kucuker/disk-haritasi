// Uygulama simgesini (1024 px PNG) çizer: swift make_icon.swift <çıktı.png>
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS simge ızgarası: 824 px yuvarlatılmış kare, ortalanmış
let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let path = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.25).cgColor)
ctx.addPath(path)
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(path)
ctx.clip()
let colors = [NSColor(srgbRed: 0.98, green: 0.99, blue: 1, alpha: 1).cgColor,
              NSColor(srgbRed: 0.90, green: 0.94, blue: 0.99, alpha: 1).cgColor] as CFArray
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size - inset), end: CGPoint(x: 0, y: inset), options: [])
ctx.restoreGState()

// Halka grafik
let center = CGPoint(x: size / 2, y: size / 2)
let radius: CGFloat = 250
let lineW: CGFloat = 110
func hex(_ h: UInt32) -> CGColor {
    NSColor(srgbRed: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1).cgColor
}
let segments: [(Double, UInt32)] = [(0.46, 0x184F95), (0.22, 0x3987E5), (0.14, 0x86B6EF), (0.10, 0xEDA100), (0.08, 0xEB6834)]
var start = Double.pi / 2
let gap = 0.05
ctx.setLineWidth(lineW)
ctx.setLineCap(.butt)
for (frac, color) in segments {
    let sweep = frac * 2 * .pi
    ctx.setStrokeColor(hex(color))
    ctx.addArc(center: center, radius: radius, startAngle: CGFloat(start - gap / 2), endAngle: CGFloat(start - sweep + gap / 2), clockwise: true)
    ctx.strokePath()
    start -= sweep
}

// Ortadaki büyüteç
ctx.setStrokeColor(hex(0x0D366B))
ctx.setLineWidth(34)
ctx.setLineCap(.round)
let lensC = CGPoint(x: center.x - 18, y: center.y + 18)
ctx.addArc(center: lensC, radius: 78, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
ctx.strokePath()
ctx.move(to: CGPoint(x: lensC.x + 58, y: lensC.y - 58))
ctx.addLine(to: CGPoint(x: lensC.x + 118, y: lensC.y - 118))
ctx.strokePath()

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
