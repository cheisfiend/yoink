import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output-AppIcon.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Unable to create graphics context")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS HIG rounded-rect inset icon shape
    let inset = s * 0.098
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.2237
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft ambient shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.015),
        blur: s * 0.035,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.24)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.36, blue: 0.94, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient background (macOS blue → indigo)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let gradColors = [
        CGColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 1.0),
        CGColor(red: 0.28, green: 0.27, blue: 0.92, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle top gloss highlight
    let glossColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.26),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let gloss = CGGradient(colorsSpace: colorSpace, colors: glossColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gloss,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.midY),
            options: []
        )
    }
    ctx.restoreGState()

    // Inner white crisp border highlight
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.006))
    ctx.strokePath()
    ctx.restoreGState()

    // Download arrow + tray glyph
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.03,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.2)
    )
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.97))
    ctx.setLineWidth(s * 0.072)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let cx = s * 0.5
    // Vertical shaft
    ctx.move(to: CGPoint(x: cx, y: s * 0.695))
    ctx.addLine(to: CGPoint(x: cx, y: s * 0.375))
    ctx.strokePath()

    // Arrowhead
    ctx.move(to: CGPoint(x: cx - s * 0.145, y: s * 0.505))
    ctx.addLine(to: CGPoint(x: cx, y: s * 0.355))
    ctx.addLine(to: CGPoint(x: cx + s * 0.145, y: s * 0.505))
    ctx.strokePath()

    // Bottom tray
    ctx.move(to: CGPoint(x: cx - s * 0.20, y: s * 0.265))
    ctx.addLine(to: CGPoint(x: cx + s * 0.20, y: s * 0.265))
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else {
        fatalError("Unable to create CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Unable to encode PNG")
    }
    return png
}

// Write native Apple ICNS container directly with embedded PNG representations.
// OSType codes per Apple ICNS spec:
let icnsEntries: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("icp6", 64),   // 64x64
    ("ic07", 128),  // 128x128
    ("ic08", 256),  // 256x256
    ("ic09", 512),  // 512x512
    ("ic10", 1024), // 512x512@2x
    ("ic11", 32),   // 16x16@2x
    ("ic12", 64),   // 32x32@2x
    ("ic13", 256),  // 128x128@2x
    ("ic14", 512)   // 256x256@2x
]

var renderedCache: [Int: Data] = [:]
var body = Data()

for (osType, px) in icnsEntries {
    let png = renderedCache[px] ?? renderIcon(size: px)
    renderedCache[px] = png

    let typeBytes = Array(osType.utf8)
    assert(typeBytes.count == 4)
    body.append(contentsOf: typeBytes)

    var chunkLength = UInt32(8 + png.count).bigEndian
    withUnsafeBytes(of: &chunkLength) { body.append(contentsOf: $0) }
    body.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: Array("icns".utf8))
var totalLength = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: &totalLength) { icnsData.append(contentsOf: $0) }
icnsData.append(body)

try icnsData.write(to: outputURL)
print("Generated \(outputURL.path) (\(icnsData.count) bytes)")
