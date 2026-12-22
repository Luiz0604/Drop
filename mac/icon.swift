import AppKit
// Gota de vidro com um "play" apontando para baixo. Desenhado em 1024 e reduzido para cada tamanho.
let out = CommandLine.arguments[1]
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])!
}
func grad(_ cs: [CGColor], _ l: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: rgb, colors: cs as CFArray, locations: l)! }
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
let all: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]

func drop(_ inset: CGFloat) -> CGPath {
    let p = CGMutablePath(), cx: CGFloat = 512, cy: CGFloat = 440, r = 205 - inset, top = 800 - inset * 1.5
    p.move(to: P(cx, top))
    p.addCurve(to: P(cx + r, cy), control1: P(cx + 40, top - 95), control2: P(cx + r, cy + 135))
    p.addArc(center: P(cx, cy), radius: r, startAngle: 0, endAngle: .pi, clockwise: true)
    p.addCurve(to: P(cx, top), control1: P(cx - r, cy + 135), control2: P(cx - 40, top - 95))
    p.closeSubpath(); return p
}
let g = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 190, cornerHeight: 190, transform: nil)
g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0x0A1030, 0.35)); g.addPath(tile); g.setFillColor(c(0x3A3FD0)); g.fillPath(); g.restoreGState()
g.saveGState(); g.addPath(tile); g.clip()
g.drawLinearGradient(grad([c(0x7A6BFF), c(0x3D4BE0), c(0x141B6B)], [0, 0.5, 1]), start: P(250, 924), end: P(774, 100), options: all)
g.drawRadialGradient(grad([c(0xFF8FC7, 0.75), c(0xFF8FC7, 0)], [0, 1]), startCenter: P(850, 860), startRadius: 0, endCenter: P(850, 860), endRadius: 480, options: [])
g.drawRadialGradient(grad([c(0x35E0FF, 0.7), c(0x35E0FF, 0)], [0, 1]), startCenter: P(250, 170), startRadius: 0, endCenter: P(250, 170), endRadius: 520, options: [])
g.addPath(tile); g.setStrokeColor(c(0xFFFFFF, 0.28)); g.setLineWidth(6); g.strokePath()
g.restoreGState()
// corpo da gota
g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -26), blur: 60, color: c(0x070B3A, 0.55)); g.addPath(drop(0)); g.setFillColor(c(0xFFFFFF, 0.9)); g.fillPath(); g.restoreGState()
g.saveGState(); g.addPath(drop(0)); g.clip()
g.drawLinearGradient(grad([c(0xFFFFFF), c(0xDDEBFF), c(0x9CCBFF)], [0, 0.5, 1]), start: P(420, 800), end: P(600, 235), options: all)
g.drawRadialGradient(grad([c(0xFFFFFF, 0.95), c(0xFFFFFF, 0)], [0, 1]), startCenter: P(560, 270), startRadius: 0, endCenter: P(560, 270), endRadius: 190, options: [])
g.restoreGState()
g.addPath(drop(5)); g.setStrokeColor(c(0xFFFFFF, 0.95)); g.setLineWidth(9); g.strokePath()
// play para baixo
let t = CGMutablePath(), a = P(425, 505), b = P(599, 505), d = P(512, 352)
t.move(to: P(512, 505)); t.addArc(tangent1End: b, tangent2End: d, radius: 26); t.addArc(tangent1End: d, tangent2End: a, radius: 26)
t.addArc(tangent1End: a, tangent2End: b, radius: 26); t.closeSubpath()
g.saveGState(); g.addPath(t); g.clip()
g.drawLinearGradient(grad([c(0x6A5CFF), c(0x2A36C9)], [0, 1]), start: P(450, 510), end: P(560, 350), options: all); g.restoreGState()
// reflexo
let h = CGMutablePath(); h.addArc(center: P(512, 440), radius: 168, startAngle: .pi * 0.86, endAngle: .pi * 1.14, clockwise: false)
g.addPath(h); g.setLineCap(.round); g.setLineWidth(17); g.setStrokeColor(c(0xFFFFFF, 0.95)); g.strokePath()

let master = g.makeImage()!
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let px = s * k
    let x = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    x.interpolationQuality = .high; x.draw(master, in: CGRect(x: 0, y: 0, width: px, height: px))
    let name = k == 1 ? "icon_\(s)x\(s).png" : "icon_\(s)x\(s)@2x.png"
    try! NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/" + name))
} }
