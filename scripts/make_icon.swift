// Usage: swift scripts/make_icon.swift Resources/AppIcon.png   (then rm Resources/AppIcon.icns and run scripts/build.sh)
import AppKit
import CoreGraphics

// Renders the Noteskart MacCare app icon (1024×1024) following Apple's macOS icon grid:
// an 824×824 rounded square inset 100 px, corner radius ≈185.
let size: CGFloat = 1024
let out = CommandLine.arguments[1]

let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError() }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
}

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
ctx.addPath(bodyPath)
ctx.setFillColor(rgb(30, 90, 200))
ctx.fillPath()
ctx.restoreGState()

// Tile gradient: teal (top) → deep blue (bottom).
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
let tileGradient = CGGradient(colorsSpace: space, colors: [rgb(20, 200, 190), rgb(30, 120, 230), rgb(40, 60, 190)] as CFArray,
                              locations: [0, 0.55, 1])!
ctx.drawLinearGradient(tileGradient, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 720, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// Soft highlight in the upper half.
let gloss = CGGradient(colorsSpace: space, colors: [rgb(255, 255, 255, 0.22), rgb(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(gloss, startCenter: CGPoint(x: 420, y: 860), startRadius: 0,
                       endCenter: CGPoint(x: 420, y: 860), endRadius: 560, options: [])
ctx.restoreGState()

// Heart = a square rotated 45° plus two circles on its upper sides.
func heartPath(center: CGPoint, side a: CGFloat) -> CGPath {
    let path = CGMutablePath()
    // Rotated square: its bottom corner is the heart's tip.
    let half = a / 2
    var t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: .pi / 4)
    path.addRect(CGRect(x: -half, y: -half, width: a, height: a), transform: t)
    // Circles centred on the midpoints of the two upper edges.
    let d = a / 2 * sqrt(2) / 2 // distance from centre to edge midpoint, projected on each axis
    t = .identity
    path.addEllipse(in: CGRect(x: center.x - d - half, y: center.y + d - half, width: a, height: a))
    path.addEllipse(in: CGRect(x: center.x + d - half, y: center.y + d - half, width: a, height: a))
    return path
}

let heartCenter = CGPoint(x: 512, y: 455)
let heart = heartPath(center: heartCenter, side: 310)

// White heart with a soft shadow (one shadow for the union, via a transparency layer).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(10, 30, 90, 0.35))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.addPath(heart)
ctx.setFillColor(rgb(255, 255, 255))
ctx.fillPath()
ctx.endTransparencyLayer()
ctx.restoreGState()

// Heartbeat line across the heart, clipped to it, in the tile's blue.
ctx.saveGState()
ctx.addPath(heart)
ctx.clip()
let s: CGFloat = 310
let cy = heartCenter.y + 60
let pts: [CGPoint] = [(-0.95, 0), (-0.32, 0), (-0.18, 0.36), (0.0, -0.46), (0.16, 0.20), (0.26, 0), (0.95, 0)]
    .map { CGPoint(x: heartCenter.x + $0.0 * s * 0.62, y: cy + $0.1 * s * 0.62) }
ctx.setLineWidth(34)
ctx.setLineJoin(.round)
ctx.setLineCap(.round)
ctx.setStrokeColor(rgb(30, 110, 225))
ctx.addLines(between: pts)
ctx.strokePath()
ctx.restoreGState()

// Four-point sparkle, top right.
func sparkle(center c: CGPoint, radius r: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let inner = r * 0.22
    p.move(to: CGPoint(x: c.x, y: c.y + r))
    p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + inner, y: c.y + inner))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x + inner, y: c.y - inner))
    p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - inner, y: c.y - inner))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x - inner, y: c.y + inner))
    p.closeSubpath()
    return p
}
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 18, color: rgb(255, 255, 255, 0.6))
ctx.setFillColor(rgb(255, 255, 255))
ctx.addPath(sparkle(center: CGPoint(x: 778, y: 800), radius: 68))
ctx.fillPath()
ctx.addPath(sparkle(center: CGPoint(x: 852, y: 702), radius: 30))
ctx.fillPath()
ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError() }
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
