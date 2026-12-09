#!/usr/bin/env swift
import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]

func renderPNG(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    // Standard macOS icon inset & continuous rounded rect (squircle-like)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.30).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.22, blue: 0.72, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded square for rich gradient background
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.30, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.82, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.36, green: 0.24, blue: 0.88, alpha: 1.0).cgColor
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // Soft radial highlight near top center
    let glowColors = [
        NSColor.white.withAlphaComponent(0.24).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        let center = CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18)
        ctx.drawRadialGradient(radial, startCenter: center, startRadius: 0, endCenter: center, endRadius: rect.width * 0.65, options: [])
    }

    // Crisp inner border
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    // 5 centered waveform bars
    let barHeights: [CGFloat] = [0.22, 0.42, 0.58, 0.38, 0.20]
    let barWidth = rect.width * 0.088
    let spacing = rect.width * 0.056
    let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * spacing
    let startX = rect.midX - totalW / 2.0

    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    ctx.setFillColor(NSColor.white.cgColor)

    for (idx, hRatio) in barHeights.enumerated() {
        let h = rect.height * hRatio
        let x = startX + CGFloat(idx) * (barWidth + spacing)
        let y = rect.midY - h / 2.0
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth / 2.0, cornerHeight: barWidth / 2.0, transform: nil)
        ctx.addPath(barPath)
        ctx.fillPath()
    }

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// Official Apple ICNS PNG chunk types
let icnsChunks: [(fourCC: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var cache: [Int: Data] = [:]
var body = Data()

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

for chunk in icnsChunks {
    let png = cache[chunk.px] ?? {
        let d = renderPNG(size: chunk.px)
        cache[chunk.px] = d
        return d
    }()
    body.append(chunk.fourCC.data(using: .ascii)!)
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try! icns.write(to: URL(fileURLWithPath: outputICNSPath))
