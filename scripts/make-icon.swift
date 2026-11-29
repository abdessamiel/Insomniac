// Renders the Insomniac app icon (1024×1024 PNG). Usage: make-icon <output.png>
import AppKit

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let gctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gctx
let ctx = gctx.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
}

// macOS icon grid: 824pt squircle centred in 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0, 0, 0, 0.35))
ctx.addPath(squircle); ctx.setFillColor(rgb(0.1, 0.1, 0.25)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(squircle); ctx.clip()

// Night-sky background (AppKit coordinates: y grows upward).
ctx.drawLinearGradient(gradient([rgb(0.06, 0.07, 0.20), rgb(0.17, 0.12, 0.38), rgb(0.36, 0.17, 0.50)], [0, 0.55, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Warm glow behind the moon.
let moonC = CGPoint(x: 455, y: 575)
ctx.drawRadialGradient(gradient([rgb(1.0, 0.70, 0.35, 0.38), rgb(1.0, 0.55, 0.30, 0)], [0, 1]),
                       startCenter: moonC, startRadius: 0, endCenter: moonC, endRadius: 430, options: [])

// Stars: four-point sparkles.
func sparkle(_ c: CGPoint, _ r: CGFloat, _ alpha: CGFloat) {
    let p = CGMutablePath()
    let k = r * 0.22
    p.move(to: CGPoint(x: c.x, y: c.y + r))
    p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y + k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x + k, y: c.y - k))
    p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y - k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x - k, y: c.y + k))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: r * 0.8, color: rgb(1, 1, 1, alpha * 0.8))
    ctx.addPath(p); ctx.setFillColor(rgb(1, 0.97, 0.9, alpha)); ctx.fillPath()
    ctx.restoreGState()
}
sparkle(CGPoint(x: 735, y: 790), 46, 1.0)
sparkle(CGPoint(x: 815, y: 655), 22, 0.85)
sparkle(CGPoint(x: 645, y: 860), 16, 0.7)
sparkle(CGPoint(x: 230, y: 815), 18, 0.6)
sparkle(CGPoint(x: 205, y: 330), 13, 0.5)
for (x, y, r) in [(330.0, 860.0, 4.0), (800.0, 520.0, 5.0), (180.0, 560.0, 4.0), (560.0, 250.0, 3.5), (880.0, 830.0, 3.5)] {
    ctx.setFillColor(rgb(1, 1, 1, 0.6))
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

// Crescent moon: big disc minus an offset disc, composited in a layer so the glow follows the shape.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 70, color: rgb(1.0, 0.72, 0.35, 0.85))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
let R: CGFloat = 255
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: moonC.x - R, y: moonC.y - R, width: R * 2, height: R * 2)); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(1.0, 0.93, 0.66), rgb(1.0, 0.76, 0.38), rgb(0.98, 0.55, 0.28)], [0, 0.5, 1]),
                       start: CGPoint(x: moonC.x - R, y: moonC.y + R), end: CGPoint(x: moonC.x + R * 0.4, y: moonC.y - R), options: [])
ctx.restoreGState()
ctx.setBlendMode(.clear)
let cut = CGPoint(x: moonC.x + 125, y: moonC.y + 95)
let r2: CGFloat = 220
ctx.fillEllipse(in: CGRect(x: cut.x - r2, y: cut.y - r2, width: r2 * 2, height: r2 * 2))
ctx.endTransparencyLayer()
ctx.restoreGState()

// Terminal badge: a frosted window with a prompt, bottom-right.
let badge = CGRect(x: 560, y: 175, width: 300, height: 205)
let badgePath = CGPath(roundedRect: badge, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: rgb(0, 0, 0, 0.35))
ctx.addPath(badgePath); ctx.setFillColor(rgb(0.08, 0.07, 0.18, 0.88)); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(badgePath); ctx.setStrokeColor(rgb(1, 1, 1, 0.22)); ctx.setLineWidth(4); ctx.strokePath()
// Traffic-light dots.
for (i, col) in [rgb(1.0, 0.37, 0.34), rgb(1.0, 0.75, 0.2), rgb(0.2, 0.8, 0.35)].enumerated() {
    ctx.setFillColor(col)
    ctx.fillEllipse(in: CGRect(x: badge.minX + 30 + CGFloat(i) * 34, y: badge.maxY - 46, width: 20, height: 20))
}
// ">_" prompt.
let green = rgb(0.42, 0.98, 0.62)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 16, color: rgb(0.42, 0.98, 0.62, 0.7))
ctx.setStrokeColor(green); ctx.setLineWidth(20); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: badge.minX + 48, y: badge.minY + 112))
ctx.addLine(to: CGPoint(x: badge.minX + 98, y: badge.minY + 78))
ctx.addLine(to: CGPoint(x: badge.minX + 48, y: badge.minY + 44))
ctx.strokePath()
ctx.setFillColor(green)
ctx.fill(CGRect(x: badge.minX + 128, y: badge.minY + 36, width: 74, height: 20))
ctx.restoreGState()

// Subtle top highlight on the tile.
ctx.drawLinearGradient(gradient([rgb(1, 1, 1, 0.10), rgb(1, 1, 1, 0)], [0, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
ctx.restoreGState()

ctx.addPath(squircle); ctx.setStrokeColor(rgb(1, 1, 1, 0.10)); ctx.setLineWidth(3); ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
