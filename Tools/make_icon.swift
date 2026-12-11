import AppKit
import CoreGraphics

// Draws the 1024×1024 ClaudeReader app icon: a chubby cartoon document mascot
// holding a "译" (translate) speech bubble, on a pastel squircle.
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

let outline = color(0x5A3B3B)
let cream = color(0xFFFDF6)
let outlineWidth: CGFloat = 20

func fillAndStroke(_ path: CGPath, fill: CGColor, stroke: CGColor = outline, width: CGFloat = outlineWidth) {
    ctx.addPath(path)
    ctx.setFillColor(fill)
    ctx.fillPath()
    ctx.addPath(path)
    ctx.setStrokeColor(stroke)
    ctx.setLineWidth(width)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.strokePath()
}

func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h), transform: nil)
}

/// A limb: thick outline-coloured stroke with a cream stroke inside.
func limb(from a: CGPoint, to b: CGPoint, control: CGPoint) {
    let path = CGMutablePath()
    path.move(to: a)
    path.addQuadCurve(to: b, control: control)
    ctx.setLineCap(.round)
    ctx.addPath(path)
    ctx.setStrokeColor(outline)
    ctx.setLineWidth(66)
    ctx.strokePath()
    ctx.addPath(path)
    ctx.setStrokeColor(cream)
    ctx.setLineWidth(66 - outlineWidth * 2)
    ctx.strokePath()
}

/// Four-point sparkle.
func sparkle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ c: CGColor) {
    let path = CGMutablePath()
    let k = r * 0.28
    path.move(to: CGPoint(x: cx, y: cy - r))
    path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + k, y: cy - k))
    path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + k, y: cy + k))
    path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - k, y: cy + k))
    path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - k, y: cy - k))
    ctx.addPath(path)
    ctx.setFillColor(c)
    ctx.fillPath()
}

// MARK: Background squircle (macOS grid: 824pt body inset 100pt)

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.25))
ctx.addPath(bodyPath)
ctx.setFillColor(color(0xFFD6B0))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
let background = CGGradient(colorsSpace: space, colors: [color(0xFFEFA8), color(0xFFC9B0), color(0xFFAFC8)] as CFArray,
                            locations: [0, 0.5, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 300, y: 100), end: CGPoint(x: 724, y: 924),
                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// Soft polka dots.
for (x, y, r) in [(190.0, 480.0, 26.0), (860.0, 560.0, 20.0), (300.0, 190.0, 16.0), (880.0, 760.0, 30.0), (175.0, 860.0, 18.0)] {
    ctx.addPath(ellipse(x, y, r * 2, r * 2))
    ctx.setFillColor(color(0xFFFFFF, 0.35))
    ctx.fillPath()
}
ctx.restoreGState()

sparkle(205, 330, 38, color(0xFFFFFF))
sparkle(262, 395, 18, color(0xFFFFFF, 0.9))
sparkle(870, 470, 24, color(0xFFFFFF))
sparkle(805, 820, 20, color(0xFFFFFF, 0.9))

// MARK: Mascot

let page = CGRect(x: 258, y: 300, width: 392, height: 506)

// Shadow on the "ground".
ctx.addPath(ellipse(455, 868, 360, 44))
ctx.setFillColor(color(0xC86A7E, 0.22))
ctx.fillPath()

// Feet peek out under the page.
fillAndStroke(ellipse(375, 832, 92, 54), fill: cream)
fillAndStroke(ellipse(535, 832, 92, 54), fill: cream)

// Left arm waving.
limb(from: CGPoint(x: 272, y: 640), to: CGPoint(x: 190, y: 560), control: CGPoint(x: 215, y: 640))

// Page body with folded corner.
let fold: CGFloat = 92
let r: CGFloat = 78
let pagePath = CGMutablePath()
pagePath.move(to: CGPoint(x: page.minX + r, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX - fold, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.minY + fold))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.maxY - r))
pagePath.addQuadCurve(to: CGPoint(x: page.maxX - r, y: page.maxY), control: CGPoint(x: page.maxX, y: page.maxY))
pagePath.addLine(to: CGPoint(x: page.minX + r, y: page.maxY))
pagePath.addQuadCurve(to: CGPoint(x: page.minX, y: page.maxY - r), control: CGPoint(x: page.minX, y: page.maxY))
pagePath.addLine(to: CGPoint(x: page.minX, y: page.minY + r))
pagePath.addQuadCurve(to: CGPoint(x: page.minX + r, y: page.minY), control: CGPoint(x: page.minX, y: page.minY))
pagePath.closeSubpath()
fillAndStroke(pagePath, fill: cream)

let foldPath = CGMutablePath()
foldPath.move(to: CGPoint(x: page.maxX - fold, y: page.minY))
foldPath.addLine(to: CGPoint(x: page.maxX - fold, y: page.minY + fold - 22))
foldPath.addQuadCurve(to: CGPoint(x: page.maxX - fold + 22, y: page.minY + fold),
                      control: CGPoint(x: page.maxX - fold, y: page.minY + fold))
foldPath.addLine(to: CGPoint(x: page.maxX, y: page.minY + fold))
foldPath.closeSubpath()
fillAndStroke(foldPath, fill: color(0xFFE3C2))

// A couple of text lines as the page's "hair".
for (y, w) in [(392.0, 190.0), (440.0, 140.0)] {
    ctx.addPath(CGPath(roundedRect: CGRect(x: page.minX + 62, y: y, width: w, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil))
    ctx.setFillColor(color(0xF0DDC6))
    ctx.fillPath()
}

// Face.
let faceX: CGFloat = 454
let eyeY: CGFloat = 572
for dx in [-66.0, 66.0] {
    ctx.addPath(ellipse(faceX + dx, eyeY, 58, 72))
    ctx.setFillColor(color(0x3B2A2A))
    ctx.fillPath()
    ctx.addPath(ellipse(faceX + dx + 11, eyeY - 15, 24, 24))
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillPath()
    ctx.addPath(ellipse(faceX + dx - 11, eyeY + 15, 11, 11))
    ctx.setFillColor(color(0xFFFFFF, 0.9))
    ctx.fillPath()
}
// Blush.
for dx in [-128.0, 128.0] {
    ctx.addPath(ellipse(faceX + dx, eyeY + 66, 66, 36))
    ctx.setFillColor(color(0xFF8FA6, 0.75))
    ctx.fillPath()
}
// Open happy mouth with a little tongue.
let mouth = CGMutablePath()
mouth.move(to: CGPoint(x: faceX - 36, y: eyeY + 56))
mouth.addQuadCurve(to: CGPoint(x: faceX + 36, y: eyeY + 56), control: CGPoint(x: faceX, y: eyeY + 60))
mouth.addQuadCurve(to: CGPoint(x: faceX - 36, y: eyeY + 56), control: CGPoint(x: faceX, y: eyeY + 126))
mouth.closeSubpath()
ctx.saveGState()
ctx.addPath(mouth)
ctx.setFillColor(color(0x6B3A3F))
ctx.fillPath()
ctx.addPath(mouth)
ctx.clip()
ctx.addPath(ellipse(faceX, eyeY + 104, 52, 36))
ctx.setFillColor(color(0xFF7D96))
ctx.fillPath()
ctx.restoreGState()

// Right arm reaching up to hold the bubble.
limb(from: CGPoint(x: 636, y: 620), to: CGPoint(x: 712, y: 430), control: CGPoint(x: 712, y: 600))

// MARK: Speech bubble with 译

let bubbleCenter = CGPoint(x: 772, y: 300)
let bubbleRadius: CGFloat = 116
let tail = CGMutablePath()
tail.move(to: CGPoint(x: bubbleCenter.x - 70, y: bubbleCenter.y + 70))
tail.addLine(to: CGPoint(x: bubbleCenter.x - 118, y: bubbleCenter.y + 150))
tail.addLine(to: CGPoint(x: bubbleCenter.x - 10, y: bubbleCenter.y + 100))
tail.closeSubpath()
fillAndStroke(tail, fill: color(0x86E0CB))
fillAndStroke(ellipse(bubbleCenter.x, bubbleCenter.y, bubbleRadius * 2, bubbleRadius * 2), fill: color(0x86E0CB))
// Cover the seam between tail and circle.
ctx.addPath(ellipse(bubbleCenter.x - 52, bubbleCenter.y + 86, 70, 40))
ctx.setFillColor(color(0x86E0CB))
ctx.fillPath()
// Shine on the bubble.
ctx.addPath(ellipse(bubbleCenter.x - 52, bubbleCenter.y - 62, 46, 26))
ctx.setFillColor(color(0xFFFFFF, 0.55))
ctx.fillPath()

// Hand over the bubble's lower edge.
fillAndStroke(ellipse(712, 418, 62, 58), fill: cream)

// Glyph: drawn with AppKit text in an unflipped context.
ctx.saveGState()
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let font = NSFont(name: "PingFangSC-Semibold", size: 128) ?? NSFont.systemFont(ofSize: 128, weight: .heavy)
let glyph = NSAttributedString(string: "译", attributes: [
    .font: font,
    .foregroundColor: NSColor(cgColor: outline)!,
])
let glyphSize = glyph.size()
glyph.draw(at: CGPoint(x: bubbleCenter.x - glyphSize.width / 2, y: (size - bubbleCenter.y) - glyphSize.height / 2 + 4))
NSGraphicsContext.current = nil
ctx.restoreGState()

// Tiny heart near the bubble.
let heart = CGMutablePath()
let hx: CGFloat = 858, hy: CGFloat = 655, hs: CGFloat = 28
heart.move(to: CGPoint(x: hx, y: hy + hs * 0.9))
heart.addCurve(to: CGPoint(x: hx - hs, y: hy), control1: CGPoint(x: hx - hs * 0.6, y: hy + hs * 0.5), control2: CGPoint(x: hx - hs, y: hy + hs * 0.25))
heart.addCurve(to: CGPoint(x: hx, y: hy - hs * 0.2), control1: CGPoint(x: hx - hs, y: hy - hs * 0.6), control2: CGPoint(x: hx - hs * 0.15, y: hy - hs * 0.6))
heart.addCurve(to: CGPoint(x: hx + hs, y: hy), control1: CGPoint(x: hx + hs * 0.15, y: hy - hs * 0.6), control2: CGPoint(x: hx + hs, y: hy - hs * 0.6))
heart.addCurve(to: CGPoint(x: hx, y: hy + hs * 0.9), control1: CGPoint(x: hx + hs, y: hy + hs * 0.25), control2: CGPoint(x: hx + hs * 0.6, y: hy + hs * 0.5))
heart.closeSubpath()
ctx.addPath(heart)
ctx.setFillColor(color(0xFF6F8F))
ctx.fillPath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
