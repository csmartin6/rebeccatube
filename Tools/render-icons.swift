import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

// Renders rebeccaTube icon artwork.
// usage: swift render.swift <outdir>

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

let plum = rgb(0x2B0A4F), berry = rgb(0x7B1FA2), pink = rgb(0xF0507A)
let gold = rgb(0xFFD166), white = rgb(0xFFFFFF)

// MARK: - Layers

func drawBack(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
    let grad = CGGradient(colorsSpace: sRGB, colors: [plum, berry, pink] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    // Soft glow behind the TV.
    let s = min(w, h)
    let glow = CGGradient(colorsSpace: sRGB, colors: [rgb(0xFFFFFF, 0.22), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: w / 2, y: h * 0.5), startRadius: 0,
                           endCenter: CGPoint(x: w / 2, y: h * 0.5), endRadius: s * 0.6, options: [])
}

func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
    return NSFont(descriptor: rounded, size: size) ?? base
}

func drawText(_ ctx: CGContext, _ text: String, font f: NSFont, color: CGColor, kern: CGFloat = 0, cx: CGFloat, cy: CGFloat) {
    let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: NSColor(cgColor: color)!, .kern: kern]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: cx - b.width / 2 - b.minX, y: cy - b.height / 2 - b.minY)
    CTLineDraw(line, ctx)
}

/// A rounded TV with antennas, a play button and a little heart.
func drawTV(_ ctx: CGContext, center c: CGPoint, width tw: CGFloat) {
    let th = tw * 0.66
    let body = CGRect(x: c.x - tw / 2, y: c.y - th / 2, width: tw, height: th)
    let line = tw * 0.075
    // Antennas
    ctx.setStrokeColor(white); ctx.setLineWidth(line * 0.8); ctx.setLineCap(.round)
    let top = CGPoint(x: c.x, y: body.maxY + tw * 0.03)
    ctx.move(to: top); ctx.addLine(to: CGPoint(x: c.x - tw * 0.2, y: body.maxY + tw * 0.24))
    ctx.move(to: top); ctx.addLine(to: CGPoint(x: c.x + tw * 0.2, y: body.maxY + tw * 0.24))
    ctx.strokePath()
    // Body
    ctx.addPath(CGPath(roundedRect: body, cornerWidth: tw * 0.16, cornerHeight: tw * 0.16, transform: nil))
    ctx.setFillColor(white); ctx.fillPath()
    // Screen
    let screen = body.insetBy(dx: line, dy: line)
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: tw * 0.11, cornerHeight: tw * 0.11, transform: nil))
    ctx.setFillColor(rgb(0x3D1466)); ctx.fillPath()
    // Play triangle
    let r = th * 0.22
    let p = CGMutablePath()
    p.move(to: CGPoint(x: c.x - r * 0.7, y: c.y + r))
    p.addLine(to: CGPoint(x: c.x + r * 1.0, y: c.y))
    p.addLine(to: CGPoint(x: c.x - r * 0.7, y: c.y - r))
    p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(pink); ctx.fillPath()
    // Heart on the corner
    drawHeart(ctx, center: CGPoint(x: body.maxX - tw * 0.02, y: body.minY + tw * 0.04), size: tw * 0.24)
}

func drawHeart(_ ctx: CGContext, center c: CGPoint, size s: CGFloat) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: c.x, y: c.y - s * 0.45))
    p.addCurve(to: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.15), control1: CGPoint(x: c.x - s * 0.2, y: c.y - s * 0.25), control2: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.1))
    p.addArc(center: CGPoint(x: c.x - s * 0.25, y: c.y + s * 0.15), radius: s * 0.25, startAngle: .pi, endAngle: 0, clockwise: true)
    p.addArc(center: CGPoint(x: c.x + s * 0.25, y: c.y + s * 0.15), radius: s * 0.25, startAngle: .pi, endAngle: 0, clockwise: true)
    p.addCurve(to: CGPoint(x: c.x, y: c.y - s * 0.45), control1: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.1), control2: CGPoint(x: c.x + s * 0.2, y: c.y - s * 0.25))
    p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(gold); ctx.fillPath()
}

/// TV — the icon's foreground.
func drawFront(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
    let s = min(w, h)
    drawTV(ctx, center: CGPoint(x: w / 2, y: h * 0.44), width: s * 0.62)
}

/// Top Shelf banner: TV + "rebeccaTube".
func drawShelf(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
    drawBack(ctx, w, h)
    // TV (0.5h) + gap (0.14h) + wordmark (~1.55h), centered as a group.
    let start = w / 2 - h * 1.095
    drawTV(ctx, center: CGPoint(x: start + h * 0.25, y: h * 0.46), width: h * 0.5)
    drawText(ctx, "rebeccaTube", font: font(h * 0.24, .black), color: white, cx: start + h * 0.64 + h * 0.775, cy: h * 0.48)
}

// MARK: - Output

enum Kind { case back, front, full, shelf }

func render(_ kind: Kind, _ w: Int, _ h: Int, _ name: String) {
    let opaque = kind != .front
    let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: info)!
    ctx.setShouldAntialias(true)
    let W = CGFloat(w), H = CGFloat(h)
    switch kind {
    case .back: drawBack(ctx, W, H)
    case .front: drawFront(ctx, W, H)
    case .full: drawBack(ctx, W, H); drawFront(ctx, W, H)
    case .shelf: drawShelf(ctx, W, H)
    }
    let url = outDir.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    print("wrote \(name) \(w)x\(h)")
}

// iPhone / iPad
render(.full, 1024, 1024, "ios-icon-1024.png")
// Apple TV home screen icon (layered)
render(.back, 400, 240, "tv-back.png");    render(.back, 800, 480, "tv-back@2x.png")
render(.front, 400, 240, "tv-front.png");  render(.front, 800, 480, "tv-front@2x.png")
// Apple TV App Store icon (layered)
render(.back, 1280, 768, "tv-store-back.png")
render(.front, 1280, 768, "tv-store-front.png")
// Top Shelf banners
render(.shelf, 1920, 720, "shelf.png");       render(.shelf, 3840, 1440, "shelf@2x.png")
render(.shelf, 2320, 720, "shelf-wide.png");  render(.shelf, 4640, 1440, "shelf-wide@2x.png")
// Preview of the TV icon with both layers
render(.full, 800, 480, "preview-tv.png")
