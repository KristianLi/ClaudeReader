import AppKit
import CoreGraphics

// Draws the 1024×1024 ClaudeReader app icon: a flat clay-coloured squircle with a light
// paper grain, an ivory open book and a darker clay bookmark ribbon. No text, no logo.
// Usage: swift Tools/make_icon.swift icon_1024.png
let size: CGFloat = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Top-left origin for easier layout.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let clay = color(0xD97757)
let clayDeep = color(0xB5583A)
let ivory = color(0xF8F4EC)

func fill(_ path: CGPath, _ c: CGColor) {
    ctx.addPath(path)
    ctx.setFillColor(c)
    ctx.fillPath()
}

/// Seeded random numbers, so every render is identical.
struct Rand {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) % 100_000) / 100_000
    }
}

/// Points along a quadratic curve.
func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, steps: Int = 24) -> [CGPoint] {
    (0...steps).map { i in
        let t = CGFloat(i) / CGFloat(steps), u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }
}

/// One page of the open book: left when `flip` is 1, right when -1.
func page(flip: CGFloat, top: CGFloat = 352, bottom: CGFloat = 700, outer: CGFloat = 232, sag: CGFloat = 40, gap: CGFloat = 9) -> CGPath {
    let x = { (v: CGFloat) in 512 + (v - 512) * flip }
    let spine = 512 - gap * flip
    let points = quad(CGPoint(x: x(outer), y: top), CGPoint(x: x((outer + 512) / 2), y: top - 34), CGPoint(x: spine, y: top + sag))
        + [CGPoint(x: spine, y: bottom + sag)]
        + quad(CGPoint(x: spine, y: bottom + sag), CGPoint(x: x((outer + 512) / 2), y: bottom - 30), CGPoint(x: x(outer), y: bottom)).dropFirst()
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    return path
}

// Background: flat clay squircle (macOS grid: 824pt body inset 100pt), soft outer shadow, paper grain.
let squircle = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: color(0x000000, 0.2))
fill(squircle, clay)
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(squircle)
ctx.clip()
var random = Rand(state: 42)
for _ in 0..<26000 {
    let x = 100 + random.next() * 824, y = 100 + random.next() * 824, d = 1 + random.next() * 2.2
    ctx.setFillColor(color(0x5A2A18, 0.025 + random.next() * 0.05))
    ctx.fillEllipse(in: CGRect(x: x, y: y, width: d, height: d))
}
ctx.restoreGState()

// Ivory open book and the bookmark ribbon.
fill(page(flip: 1), ivory)
fill(page(flip: -1), ivory)
let ribbon = CGMutablePath()
ribbon.addLines(between: [CGPoint(x: 606, y: 380), CGPoint(x: 650, y: 384), CGPoint(x: 650, y: 812),
                          CGPoint(x: 628, y: 790), CGPoint(x: 606, y: 812)])
ribbon.closeSubpath()
fill(ribbon, clayDeep)

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
