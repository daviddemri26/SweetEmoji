import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift Tools/icon.swift <output.iconset>\n".utf8))
    exit(2)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: rgb, components: channels + [alpha])!
}

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }

func surface(_ w: Int, _ h: Int) -> CGContext {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setShouldAntialias(true)
    return c
}

func gradient(_ c: CGContext, _ colors: [CGColor], _ a: CGPoint, _ b: CGPoint) {
    let stops = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
    c.drawLinearGradient(stops, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// All positions are relative to the center of a 1024 pt square.
let radius: CGFloat = 466
let disk = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)

// Keep the face centered independently of the folded corner.
func drawSmiley(_ c: CGContext, small: Bool) {
    c.saveGState()
    defer { c.restoreGState() }
    c.addEllipse(in: disk)
    c.clip()
    gradient(c, [color(0xFFEA73), color(0xFFD535), color(0xFFB212)], point(0, radius), point(0, -radius))
    if !small {
        c.setStrokeColor(color(0xFFFED3, 0.57))
        c.setLineWidth(8)
        c.strokeEllipse(in: disk)
    }
    let ink = color(0x1F2033)
    c.setFillColor(ink)
    let rx: CGFloat = small ? 56 : 48
    let ry: CGFloat = small ? 72 : 64
    for x: CGFloat in [-152, 152] {
        c.fillEllipse(in: CGRect(x: x - rx, y: 138 - ry, width: 2 * rx, height: 2 * ry))
    }
    // Center of the arc at t = 0.5 is (0, -172). Ink extents are ±202 (±210 at small sizes).
    c.setLineCap(.round)
    c.setLineWidth(small ? 76 : 60)
    c.setStrokeColor(ink)
    c.move(to: point(-214, -43))
    c.addCurve(to: point(214, -43), control1: point(-127, -215), control2: point(127, -215))
    c.strokePath()
}

struct Peel {
    let distance: CGFloat = 300
    let tilt: CGFloat = 51.5 * .pi / 180
    var angle: CGFloat { asin(distance / radius) }

    // The reverse side is the circular segment reflected across the crease.
    func shape(reverse: Bool) -> CGPath {
        let path = CGMutablePath()
        let pivot = CGAffineTransform(rotationAngle: tilt)
        path.addArc(center: point(0, reverse ? -2 * distance : 0), radius: radius,
                    startAngle: reverse ? .pi - angle : -angle,
                    endAngle: reverse ? angle : .pi + angle, clockwise: reverse, transform: pivot)
        path.closeSubpath()
        return path
    }

    func overlay(_ c: CGContext, scale: CGFloat, small: Bool) {
        c.saveGState()
        defer { c.restoreGState() }
        let flap = shape(reverse: true)
        c.saveGState()
        c.setShadow(offset: CGSize(width: -12 * scale, height: 15 * scale),
                    blur: 32 * scale, color: color(0x6F3206, small ? 0.55 : 0.44))
        c.setFillColor(color(0xFFFEF9))
        c.addPath(flap)
        c.fillPath()
        c.restoreGState()
        if !small {
            c.saveGState()
            c.setShadow(offset: CGSize(width: -2 * scale, height: 3 * scale), blur: 10 * scale,
                        color: color(0x71340C, 0.18))
            c.setFillColor(color(0xFFFFFF))
            c.addPath(flap)
            c.fillPath()
            c.restoreGState()
        }
        c.addPath(flap)
        c.clip()
        c.rotate(by: tilt)
        let paper = [0xBEB3A2, 0xDCD3C3, 0xF5F0E6, 0xFFFFFF, 0xFFFFFF, 0xFFF7E8].map { color($0) }
        let light = CGGradient(colorsSpace: rgb, colors: paper as CFArray,
                               locations: [0, 0.14, 0.36, 0.64, 0.75, 1])!
        c.drawLinearGradient(light, start: point(0, -distance), end: point(0, radius - 2 * distance),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        if !small {
            c.setLineWidth(6)
            c.setStrokeColor(color(0xFFFFFF, 0.80))
            c.strokeEllipse(in: disk.offsetBy(dx: 0, dy: -2 * distance))
        }
    }
}

func render(pixels: Int) throws -> Data {
    let s = CGFloat(pixels) / 1024
    let small = pixels < 128
    let canvas = surface(pixels, pixels)
    canvas.scaleBy(x: s, y: s)
    canvas.translateBy(x: 512, y: 512)
    drawSmiley(canvas, small: small)
    let smiley = canvas.makeImage()!

    // Mask the printed face at its original 1:1 size. Only the overlay is rotated.
    let c = surface(pixels, pixels)
    c.scaleBy(x: s, y: s)
    c.translateBy(x: 512, y: 512)
    let paper = Peel()
    let outline = paper.shape(reverse: false)
    c.saveGState()
    if !small {
        c.setShadow(offset: CGSize(width: 0, height: -11 * s), blur: 18 * s, color: color(0x4F2600, 0.21))
    }
    c.setFillColor(color(0xFFB615))
    c.addPath(outline)
    c.fillPath()
    c.restoreGState()
    c.addPath(outline)
    c.clip()
    c.interpolationQuality = .none
    c.draw(smiley, in: CGRect(x: -512, y: -512, width: 1024, height: 1024))
    paper.overlay(c, scale: s, small: small)
    let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return png
}

for points in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let suffix = density == 1 ? "" : "@2x"
        let name = "icon_\(points)x\(points)\(suffix).png"
        try render(pixels: points * density).write(to: folder.appendingPathComponent(name))
    }
}
