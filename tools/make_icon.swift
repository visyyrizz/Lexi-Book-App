// Renders the Lexi app icon: an open book with one word highlighted inside a scanner frame.
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Background gradient
let bg = CGGradient(colorsSpace: cs, colors: [c(0xFFA94D), c(0xF0620F)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])

// Pages
func page(mirror: Bool) -> CGPath {
    let p = CGMutablePath()
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: mirror ? S - x : x, y: y) }
    p.move(to: pt(512, 300))
    p.addQuadCurve(to: pt(170, 335), control: pt(330, 365))
    p.addLine(to: pt(170, 715))
    p.addQuadCurve(to: pt(512, 690), control: pt(330, 770))
    p.closeSubpath()
    return p
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: c(0x7A2E00, 0.35))
ctx.setFillColor(c(0xFFFFFF))
ctx.addPath(page(mirror: false)); ctx.addPath(page(mirror: true)); ctx.fillPath()
ctx.restoreGState()
// Spine shading
ctx.setFillColor(c(0xF3E7DD))
ctx.fill(CGRect(x: 508, y: 300, width: 8, height: 390))

// Text lines
func bar(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ color: CGColor, h: CGFloat = 22) {
    ctx.setFillColor(color)
    ctx.addPath(CGPath(roundedRect: CGRect(x: x0, y: y - h / 2, width: x1 - x0, height: h),
                       cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
    ctx.fillPath()
}
let gray = c(0xE6D9CF)
let ys: [CGFloat] = [625, 568, 511, 454, 397]
for (i, y) in ys.enumerated() {
    bar(222, i == 4 ? 380 : 462, y, gray)
    if i == 0 || i == 4 { bar(562, i == 4 ? 720 : 802, y, gray) }
}
// Highlighted word on the right page
let word = CGRect(x: 608, y: 489, width: 150, height: 44)
ctx.setFillColor(c(0xF0620F))
ctx.addPath(CGPath(roundedRect: word, cornerWidth: 12, cornerHeight: 12, transform: nil)); ctx.fillPath()

// Scanner corner brackets around the word
let f = word.insetBy(dx: -26, dy: -26), L: CGFloat = 30
ctx.setStrokeColor(c(0x3A1A05)); ctx.setLineWidth(10); ctx.setLineCap(.round); ctx.setLineJoin(.round)
for (corner, dx, dy) in [(CGPoint(x: f.minX, y: f.maxY), 1.0, -1.0), (CGPoint(x: f.maxX, y: f.maxY), -1.0, -1.0),
                         (CGPoint(x: f.minX, y: f.minY), 1.0, 1.0), (CGPoint(x: f.maxX, y: f.minY), -1.0, 1.0)] {
    ctx.move(to: CGPoint(x: corner.x, y: corner.y + dy * L))
    ctx.addLine(to: corner)
    ctx.addLine(to: CGPoint(x: corner.x + dx * L, y: corner.y))
}
ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
