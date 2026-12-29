// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later
// Generates the Dize icon as vectors: swift design/icon.swift <project folder> [preview.png]
import AppKit

typealias Point = (x: Double, y: Double)

/// A smooth curve through the peaks and troughs, horizontal at each one. Coordinates are 0–1, y points down.
/// `radius` is the smallest radius of the peaks; it must be larger than half the line width so their insides don't become pointed.
func curve(_ points: [Point], size: Double, radius: Double) -> CGMutablePath {
    let path = CGMutablePath()
    func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * size, y: y * size) }
    path.move(to: at(points[0].x, points[0].y))
    for (index, (from, to)) in zip(points, points.dropFirst()).enumerated() {
        let dx = to.x - from.x, dy = to.y - from.y
        let isLast = index == points.count - 2
        let reach = isLast ? 0.4 * dx : min(max(0.5 * dx, (2 / 3 * abs(dy) * radius).squareRoot()), 0.86 * dx)
        // The ends are not horizontal; they follow the direction of the line.
        path.addCurve(to: at(to.x, to.y),
                      control1: index == 0 ? at(from.x + 0.3 * dx, from.y + 0.3 * dy) : at(from.x + reach, from.y),
                      control2: isLast ? at(to.x - 0.33 * dx, to.y - 0.55 * dy) : at(to.x - reach, to.y))
    }
    return path
}

/// Splits the curve in two at the given x.
func split(_ path: CGPath, at x: Double) -> (CGPath, CGPath) {
    var samples: [CGPoint] = [], last = CGPoint.zero
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: samples.append(p[0]); last = p[0]
        case .addCurveToPoint:
            for step in 1...60 {
                let t = Double(step) / 60, u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                samples.append(CGPoint(x: a * last.x + b * p[0].x + c * p[1].x + d * p[2].x,
                                       y: a * last.y + b * p[0].y + c * p[1].y + d * p[2].y))
            }
            last = p[2]
        default: break
        }
    }
    let cut = samples.lastIndex { $0.x <= x }!
    func line(_ points: ArraySlice<CGPoint>) -> CGPath {
        let path = CGMutablePath(); path.addLines(between: Array(points)); return path
    }
    return (line(samples[...cut]), line(samples[cut...]))
}

/// Turns the line into a filled shape. Only the outer end is round; the seam between the colors is flat.
func outline(_ path: CGPath, width: Double, roundCap: CGPoint) -> CGPath {
    let body = path.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 10)
    let cap = CGPath(ellipseIn: CGRect(x: roundCap.x - width / 2, y: roundCap.y - width / 2, width: width, height: width), transform: nil)
    return body.normalized(using: .winding).union(cap, using: .winding)
}

func svg(_ path: CGPath, size: Double, fill: String) -> String {
    var d = ""
    func f(_ p: CGPoint) -> String { String(format: "%.2f %.2f", p.x, p.y) }
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: d += "M\(f(p[0]))"
        case .addLineToPoint: d += "L\(f(p[0]))"
        case .addQuadCurveToPoint: d += "Q\(f(p[0])) \(f(p[1]))"
        case .addCurveToPoint: d += "C\(f(p[0])) \(f(p[1])) \(f(p[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    let s = Int(size)
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(s)\" height=\"\(s)\" viewBox=\"0 0 \(s) \(s)\"><path fill=\"\(fill)\" d=\"\(d)\"/></svg>\n"
}

// MARK: - App icon

let size = 1024.0, width = 60.0
let points: [Point] = [(0.122, 0.596), (0.242, 0.368), (0.333, 0.632), (0.421, 0.453), (0.496, 0.603), (0.562, 0.509), (0.669, 0.586), (0.881, 0.524)]
let line = curve(points, size: size, radius: 0.036)
let (wave, underline) = split(line, at: 0.611 * size)
let waveShape = outline(wave, width: width, roundCap: CGPoint(x: points[0].x * size, y: points[0].y * size))
let underlineShape = outline(underline, width: width, roundCap: CGPoint(x: points.last!.x * size, y: points.last!.y * size))

// MARK: - Menu bar icon (two waves for the small size)

let menuSize = 18.0
let menuPoints: [Point] = [(0.05, 0.64), (0.22, 0.24), (0.37, 0.76), (0.51, 0.42), (0.67, 0.68), (0.95, 0.57)]
let menuLine = curve(menuPoints, size: menuSize, radius: 0.07)
let menuShape = menuLine.copy(strokingWithWidth: 1.8, lineCap: .round, lineJoin: .round, miterLimit: 10).normalized(using: .winding)

// MARK: - Files

let root = URL(fileURLWithPath: CommandLine.arguments[1])
func write(_ text: String, _ path: String) throws {
    let url = root.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}
try write(svg(waveShape, size: size, fill: "#FFFAF0"), "Dize/AppIcon.icon/Assets/wave.svg")
try write(svg(underlineShape, size: size, fill: "#FAB833"), "Dize/AppIcon.icon/Assets/underline.svg")
try write("""
{
  "fill" : { "linear-gradient" : [ "srgb:0.05100,0.10200,0.26700,1.00000", "srgb:0.02000,0.04300,0.13300,1.00000" ] },
  "groups" : [
    {
      "layers" : [
        { "glass" : false, "image-name" : "wave.svg", "name" : "Wave" },
        { "glass" : false, "image-name" : "underline.svg", "name" : "Underline" }
      ],
      "shadow" : { "kind" : "none", "opacity" : 0 },
      "specular" : false,
      "translucency" : { "enabled" : false, "value" : 0 }
    }
  ],
  "supported-platforms" : { "squares" : [ "macOS" ] }
}

""", "Dize/AppIcon.icon/icon.json")
try write(svg(menuShape, size: menuSize, fill: "#000000"), "Dize/Assets.xcassets/MenuIcon.imageset/menu.svg")
try write("""
{
  "images" : [ { "filename" : "menu.svg", "idiom" : "universal" } ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "preserves-vector-representation" : true, "template-rendering-intent" : "template" }
}

""", "Dize/Assets.xcassets/MenuIcon.imageset/Contents.json")
try write("{ \"info\" : { \"author\" : \"xcode\", \"version\" : 1 } }\n", "Dize/Assets.xcassets/Contents.json")

// MARK: - Preview

guard CommandLine.arguments.count > 2 else { exit(0) }
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1400, pixelsHigh: 640, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: sheet)!
NSGraphicsContext.current = context
let cg = context.cgContext
NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1400, height: 640).fill()
func draw(x: Double, y: Double, side: Double) {
    cg.saveGState()
    cg.translateBy(x: x, y: y + side); cg.scaleBy(x: side / size, y: -side / size)
    cg.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: size, height: size), cornerWidth: size * 0.225, cornerHeight: size * 0.225, transform: nil)); cg.clip()
    let gradient = CGGradient(colorsSpace: nil, colors: [CGColor(srgbRed: 0.051, green: 0.102, blue: 0.267, alpha: 1), CGColor(srgbRed: 0.02, green: 0.043, blue: 0.133, alpha: 1)] as CFArray, locations: nil)!
    cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size), options: [])
    cg.addPath(underlineShape); cg.setFillColor(CGColor(srgbRed: 0.98, green: 0.72, blue: 0.2, alpha: 1)); cg.fillPath()
    cg.addPath(waveShape); cg.setFillColor(CGColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: 1)); cg.fillPath()
    cg.restoreGState()
}
draw(x: 40, y: 80, side: 500)
var x = 600.0
for side in [128.0, 64, 32, 16] { draw(x: x, y: 80, side: side); x += side + 24 }
if let reference = NSImage(contentsOf: root.appending(path: "design/logo-1e.png")) {
    reference.draw(in: NSRect(x: 600, y: 270, width: 310, height: 310))
}
for (offset, scale, dark) in [(950.0, 2.0, false), (1130.0, 2.0, true), (950.0, 6.0, false)] {
    let y = scale == 6 ? 380.0 : 290.0
    let box = NSRect(x: offset, y: y, width: menuSize * scale + 20, height: menuSize * scale + 20)
    (dark ? NSColor(white: 0.12, alpha: 1) : .white).setFill(); box.fill()
    cg.saveGState(); cg.translateBy(x: offset + 10, y: y + 10 + menuSize * scale); cg.scaleBy(x: scale, y: -scale)
    cg.addPath(menuShape); cg.setFillColor(dark ? .white : .black); cg.fillPath(); cg.restoreGState()
}
try sheet.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
