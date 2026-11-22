import AppKit
// Usage: swiftc -O -o /tmp/draw-icon scripts/draw-icon.swift && /tmp/draw-icon icon_1024.png
// Notchy icon: monochrome island at sea. Drawn on a 1024 canvas, y-down.
let W: CGFloat = 1024
let out = CommandLine.arguments[1]
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: Int(W), height: Int(W), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: W); ctx.scaleBy(x: 1, y: -1)
func white(_ a: CGFloat) -> CGColor { CGColor(gray: 1, alpha: a) }

// macOS icon grid: 824pt squircle-ish rounded rect centered, drop shadow
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: CGColor(gray: 0, alpha: 0.45))
ctx.addPath(tilePath); ctx.setFillColor(CGColor(gray: 0.04, alpha: 1)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState(); ctx.addPath(tilePath); ctx.clip()
// subtle vertical gradient: sky slightly lighter than sea
let grad = CGGradient(colorsSpace: cs, colors: [CGColor(gray: 0.16, alpha: 1), CGColor(gray: 0.02, alpha: 1)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])

// crescent moon
let moon = CGPoint(x: 720, y: 290)
ctx.setFillColor(white(1)); ctx.fillEllipse(in: CGRect(x: moon.x - 62, y: moon.y - 62, width: 124, height: 124))
ctx.setBlendMode(.clear); ctx.fillEllipse(in: CGRect(x: moon.x - 36, y: moon.y - 82, width: 124, height: 124)); ctx.setBlendMode(.normal)
// clear punched the gradient too; repaint sky behind the bite
ctx.saveGState(); ctx.setBlendMode(.destinationOver)
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: []); ctx.restoreGState()

// island mound
let horizon: CGFloat = 610
let island = CGMutablePath()
island.move(to: CGPoint(x: 300, y: horizon))
island.addCurve(to: CGPoint(x: 724, y: horizon), control1: CGPoint(x: 380, y: horizon - 120), control2: CGPoint(x: 640, y: horizon - 120))
island.closeSubpath()
ctx.addPath(island); ctx.setFillColor(white(1)); ctx.fillPath()

// palm trunk: tapered curve
let base = CGPoint(x: 540, y: horizon - 70), top = CGPoint(x: 470, y: 380)
let trunk = CGMutablePath()
trunk.move(to: CGPoint(x: base.x - 16, y: base.y + 10))
trunk.addQuadCurve(to: CGPoint(x: top.x - 6, y: top.y), control: CGPoint(x: 520, y: 470))
trunk.addLine(to: CGPoint(x: top.x + 8, y: top.y + 4))
trunk.addQuadCurve(to: CGPoint(x: base.x + 16, y: base.y + 10), control: CGPoint(x: 548, y: 470))
trunk.closeSubpath()
ctx.addPath(trunk); ctx.fillPath()

// fronds: curved leaves radiating from crown
func frond(_ angle: CGFloat, _ len: CGFloat, droop: CGFloat) {
    let a = angle * .pi / 180
    let tip = CGPoint(x: top.x + cos(a) * len, y: top.y + sin(a) * len + droop)
    let mid = CGPoint(x: top.x + cos(a) * len * 0.55, y: top.y + sin(a) * len * 0.55 - 28)
    let n = CGPoint(x: -sin(a) * 38, y: cos(a) * 38)
    let p = CGMutablePath()
    p.move(to: top)
    p.addQuadCurve(to: tip, control: CGPoint(x: mid.x + n.x, y: mid.y + n.y))
    p.addQuadCurve(to: top, control: CGPoint(x: mid.x - n.x * 0.15, y: mid.y - n.y * 0.15 + 30))
    ctx.addPath(p); ctx.fillPath()
}
for (ang, len, d) in [(180.0, 150.0, 40.0), (215, 130, 10), (250, 95, 0), (290, 100, 0), (325, 135, 15), (0, 150, 45)] as [(CGFloat, CGFloat, CGFloat)] {
    frond(ang, len, droop: d)
}

// sea: wavy lines fading toward the bottom
ctx.setLineCap(.round); ctx.setStrokeColor(white(1))
for (i, y) in stride(from: horizon + 50, through: 900, by: 62).enumerated() {
    let p = CGMutablePath(); let amp: CGFloat = 10, wl: CGFloat = 92
    let inset: CGFloat = 170 - CGFloat(i) * 22
    let count = floor((824 - 2 * inset) / wl)
    var x = 512 - count * wl / 2; let end = 512 + count * wl / 2
    p.move(to: CGPoint(x: x, y: y))
    while x < end - 1 {
        p.addQuadCurve(to: CGPoint(x: x + wl / 2, y: y), control: CGPoint(x: x + wl / 4, y: y - amp))
        p.addQuadCurve(to: CGPoint(x: x + wl, y: y), control: CGPoint(x: x + wl * 3 / 4, y: y + amp))
        x += wl
    }
    ctx.addPath(p); ctx.setLineWidth(14); ctx.setAlpha(1 - CGFloat(i) * 0.22); ctx.strokePath()
}
ctx.setAlpha(1)
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
