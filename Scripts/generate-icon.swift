#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Darwin
import Foundation

/// Pure geometric renderer for Bregda's macOS icon and iconset.
/// Mark concept: two architectural half-capsule chambers forming an abstract "B".
/// The upper chamber stays anchored at the spine (direct browser launch); the lower
/// chamber shifts right out of a recessed track (Old Norse "bregda": flash & shift form,
/// echoing Cmd+digit profile switching).

private func rgb(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

private func halfCapsulePath(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, leftR: CGFloat) -> CGPath {
    let rRight = h / 2.0
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x + leftR, y: y))
    p.addLine(to: CGPoint(x: x + w - rRight, y: y))
    p.addArc(
        center: CGPoint(x: x + w - rRight, y: y + rRight),
        radius: rRight,
        startAngle: -.pi / 2.0,
        endAngle: .pi / 2.0,
        clockwise: false
    )
    p.addLine(to: CGPoint(x: x + leftR, y: y + h))
    p.addArc(
        center: CGPoint(x: x + leftR, y: y + h - leftR),
        radius: leftR,
        startAngle: .pi / 2.0,
        endAngle: .pi,
        clockwise: false
    )
    p.addLine(to: CGPoint(x: x, y: y + leftR))
    p.addArc(
        center: CGPoint(x: x + leftR, y: y + leftR),
        radius: leftR,
        startAngle: .pi,
        endAngle: 1.5 * .pi,
        clockwise: false
    )
    p.closeSubpath()
    return p
}

private func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    let u = s / 1024.0
    let margin = 100.0 * u
    let cornerRadius = 185.0 * u
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2.0, height: s - margin * 2.0)

    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))

    let squircle = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).cgPath

    // Soft macOS icon elevation shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14.0 * u),
        blur: 24.0 * u,
        color: rgb(0x000000, 0.34)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(rgb(0x101116))
    ctx.fillPath()
    ctx.restoreGState()

    // Deep obsidian architectural tile
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgb(0x1D1F27), rgb(0x111218), rgb(0x0B0C10)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
    )
    ctx.restoreGState()

    // Subtle hairline specular edge
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.14))
    ctx.setLineWidth(max(1.0, 2.5 * u))
    ctx.strokePath()
    ctx.restoreGState()

    // Swiss-grid shifted-B mark
    let cx = rect.midX
    let cy = rect.midY
    let gap = 36.0 * u
    let h = 194.0 * u
    let topW = 352.0 * u
    let botW = 352.0 * u
    let shift = 80.0 * u
    let leftR = 22.0 * u

    let totalW = botW + shift
    // Slight +6u optical compensation for rounded right counterweight
    let baseX = cx - totalW / 2.0 + 6.0 * u
    let topY = cy + gap / 2.0
    let botY = cy - gap / 2.0 - h

    // Exposed sliding track behind lower chamber
    let track = halfCapsulePath(x: baseX, y: botY, w: botW * 0.72, h: h, leftR: leftR)
    ctx.saveGState()
    ctx.addPath(track)
    ctx.setFillColor(rgb(0xF6F6F2, 0.25))
    ctx.fillPath()
    ctx.restoreGState()

    func fillChamber(_ path: CGPath, bounds: CGRect, castLeftShadow: Bool) {
        if castLeftShadow {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: -9.0 * u, height: 0),
                blur: 18.0 * u,
                color: rgb(0x000000, 0.36)
            )
            ctx.addPath(path)
            ctx.setFillColor(rgb(0xF7F7F3))
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let fgGrad = CGGradient(
            colorsSpace: cs,
            colors: [rgb(0xFFFFFF), rgb(0xEAEAE4)] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(
            fgGrad,
            start: CGPoint(x: bounds.midX, y: bounds.maxY),
            end: CGPoint(x: bounds.midX, y: bounds.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // Upper chamber (Slot 1: anchored)
    let topRect = CGRect(x: baseX, y: topY, width: topW, height: h)
    fillChamber(
        halfCapsulePath(x: baseX, y: topY, w: topW, h: h, leftR: leftR),
        bounds: topRect,
        castLeftShadow: false
    )

    // Lower chamber (Slot 2 + Cmd+2: shifted cleanly right)
    let botRect = CGRect(x: baseX + shift, y: botY, width: botW, height: h)
    fillChamber(
        halfCapsulePath(x: baseX + shift, y: botY, w: botW, h: h, leftR: leftR),
        bounds: botRect,
        castLeftShadow: true
    )

    return ctx.makeImage()
}

private func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "generate-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    try data.write(to: url)
}

private func isSafeTempPath(_ path: String) -> Bool {
    path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") || path.hasPrefix("/var/folders/")
}

private func makeTempWorkspace() throws -> URL {
    var tmpRoot = NSTemporaryDirectory()
    if !tmpRoot.hasSuffix("/") { tmpRoot += "/" }
    guard isSafeTempPath(tmpRoot) else {
        throw NSError(domain: "generate-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsafe TMPDIR: \(tmpRoot)"])
    }
    let template = tmpRoot + "bregda-icon-XXXXXX"
    let templateCopy = strdup(template)!
    defer { free(templateCopy) }
    guard let created = mkdtemp(templateCopy) else {
        throw NSError(domain: "generate-icon", code: 3, userInfo: [NSLocalizedDescriptionKey: "mkdtemp failed"])
    }
    let path = String(cString: created)
    guard isSafeTempPath(path) else {
        throw NSError(domain: "generate-icon", code: 4, userInfo: [NSLocalizedDescriptionKey: "Refusing unsafe temp path: \(path)"])
    }
    return URL(fileURLWithPath: path, isDirectory: true)
}

private func removeTreeIfSafe(at url: URL) {
    guard isSafeTempPath(url.path) else { return }
    try? FileManager.default.removeItem(at: url)
}

private let iconsetEntries: [(filename: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift Scripts/generate-icon.swift <output-icns> [preview-512-png]\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let previewPNG = CommandLine.arguments.count >= 3 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil

try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

let tempRoot = try makeTempWorkspace()
defer { removeTreeIfSafe(at: tempRoot) }

let iconsetDir = tempRoot.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

for entry in iconsetEntries {
    guard let image = renderIcon(pixelSize: entry.pixels) else {
        fputs("Failed to render \(entry.pixels)px icon\n", stderr)
        exit(1)
    }
    try writePNG(image, to: iconsetDir.appendingPathComponent(entry.filename))
    if let previewPNG, entry.filename == "icon_512x512.png" {
        try FileManager.default.createDirectory(at: previewPNG.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePNG(image, to: previewPNG)
    }
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
let errPipe = Pipe()
process.standardError = errPipe
try process.run()
process.waitUntilExit()
if process.terminationStatus != 0 {
    let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "unknown error"
    fputs("iconutil failed: \(msg)\n", stderr)
    exit(1)
}
print("Wrote \(outputICNS.path)")
