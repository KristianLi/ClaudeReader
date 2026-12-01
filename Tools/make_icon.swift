import AppKit
import CoreGraphics

// Draws the 1024×1024 ClaudeReader app icon (macOS icon grid: 824pt body inset 100pt).
let size: CGFloat = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Flip to top-left origin for easier layout.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Body: rounded square with soft shadow and vertical gradient.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.28))
ctx.addPath(bodyPath)
ctx.setFillColor(color(0x4B4FD6))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
let gradient = CGGradient(colorsSpace: space, colors: [color(0x6366F1), color(0x2563EB), color(0x0E7490)] as CFArray,
                          locations: [0, 0.55, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
// Subtle top sheen.
let sheen = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.18), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 480), options: [])
ctx.restoreGState()

// Page: white sheet with folded corner.
let page = CGRect(x: 262, y: 218, width: 460, height: 588)
let fold: CGFloat = 96
let pagePath = CGMutablePath()
pagePath.move(to: CGPoint(x: page.minX + 36, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX - fold, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.minY + fold))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.maxY - 36))
pagePath.addQuadCurve(to: CGPoint(x: page.maxX - 36, y: page.maxY), control: CGPoint(x: page.maxX, y: page.maxY))
pagePath.addLine(to: CGPoint(x: page.minX + 36, y: page.maxY))
pagePath.addQuadCurve(to: CGPoint(x: page.minX, y: page.maxY - 36), control: CGPoint(x: page.minX, y: page.maxY))
pagePath.addLine(to: CGPoint(x: page.minX, y: page.minY + 36))
pagePath.addQuadCurve(to: CGPoint(x: page.minX + 36, y: page.minY), control: CGPoint(x: page.minX, y: page.minY))
pagePath.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: color(0x0B1340, 0.35))
ctx.addPath(pagePath)
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
ctx.restoreGState()
// Folded corner.
let foldPath = CGMutablePath()
foldPath.move(to: CGPoint(x: page.maxX - fold, y: page.minY))
foldPath.addLine(to: CGPoint(x: page.maxX - fold, y: page.minY + fold - 18))
foldPath.addQuadCurve(to: CGPoint(x: page.maxX - fold + 18, y: page.minY + fold),
                      control: CGPoint(x: page.maxX - fold, y: page.minY + fold))
foldPath.addLine(to: CGPoint(x: page.maxX, y: page.minY + fold))
foldPath.closeSubpath()
ctx.addPath(foldPath)
ctx.setFillColor(color(0xDCE3F2))
ctx.fillPath()

// Text lines, one highlighted as a selection.
func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: CGColor, h: CGFloat = 26) {
    ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
    ctx.setFillColor(c)
    ctx.fillPath()
}
let lineColor = color(0xC5CCDB)
let left = page.minX + 56
bar(left, 300, 250, color(0x94A3B8), h: 34)   // title
bar(left, 384, 330, lineColor)
// Selected line: amber highlight behind a darker bar.
ctx.addPath(CGPath(roundedRect: CGRect(x: left - 16, y: 438, width: 372, height: 58), cornerWidth: 14, cornerHeight: 14, transform: nil))
ctx.setFillColor(color(0xFDE68A))
ctx.fillPath()
bar(left, 454, 340, color(0x475569))
bar(left, 528, 300, lineColor)
bar(left, 590, 330, lineColor)
bar(left, 652, 200, lineColor)

// Translate badge: orange circle with 译.
let badgeCenter = CGPoint(x: 708, y: 724)
let badgeRadius: CGFloat = 132
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: color(0x7C2D12, 0.4))
ctx.addEllipse(in: CGRect(x: badgeCenter.x - badgeRadius, y: badgeCenter.y - badgeRadius, width: badgeRadius * 2, height: badgeRadius * 2))
ctx.setFillColor(color(0xF97316))
ctx.fillPath()
ctx.restoreGState()
ctx.addEllipse(in: CGRect(x: badgeCenter.x - badgeRadius + 8, y: badgeCenter.y - badgeRadius + 8,
                          width: badgeRadius * 2 - 16, height: badgeRadius * 2 - 16))
ctx.setStrokeColor(color(0xFFFFFF, 0.35))
ctx.setLineWidth(6)
ctx.strokePath()

// Glyph: draw with AppKit text in an unflipped graphics context.
ctx.saveGState()
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let font = NSFont(name: "PingFangSC-Semibold", size: 150) ?? NSFont.systemFont(ofSize: 150, weight: .bold)
let glyph = NSAttributedString(string: "译", attributes: [.font: font, .foregroundColor: NSColor.white])
let glyphSize = glyph.size()
let glyphOrigin = CGPoint(x: badgeCenter.x - glyphSize.width / 2, y: (size - badgeCenter.y) - glyphSize.height / 2 + 6)
glyph.draw(at: glyphOrigin)
NSGraphicsContext.current = nil
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
