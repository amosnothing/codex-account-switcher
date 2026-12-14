#!/usr/bin/env swift
/// Generates macOS 11+ compliant app icon assets (`assets/app-icon-1024.png` and `assets/AppIcon.icns`)
/// from `assets/uniswitch.svg` using Apple's 824x824 continuous squircle grid on a
/// transparent 1024x1024 canvas.

import AppKit
import Foundation
import SwiftUI

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let assetsURL = rootURL.appendingPathComponent("assets", isDirectory: true)
let logoURL = assetsURL.appendingPathComponent("uniswitch.svg")
let masterPNGURL = assetsURL.appendingPathComponent("app-icon-1024.png")
let icnsURL = assetsURL.appendingPathComponent("AppIcon.icns")

guard let logo = NSImage(contentsOf: logoURL),
    let logoCG = logo.cgImage(forProposedRect: nil, context: nil, hints: nil)
else {
    fputs("Failed to load \(logoURL.path)\n", stderr)
    exit(1)
}

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func renderIcon(pixels: Int) -> Data {
    let scale = CGFloat(pixels) / 1024.0
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to create CGContext for \(pixels)px\n", stderr)
        exit(1)
    }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.scaleBy(x: scale, y: scale)

    // macOS 11+ HIG icon grid: 824x824 continuous squircle centered at (100, 100).
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = RoundedRectangle(cornerRadius: 185.4, style: .continuous)
        .path(in: tileRect)
        .cgPath

    // Soft downward drop shadow well inside the 100px outer margin (negative Y in CG coords).
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12 * scale),
        blur: 24 * scale,
        color: CGColor(colorSpace: colorSpace, components: [17 / 255.0, 24 / 255.0, 39 / 255.0, 0.25])!
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [248 / 255.0, 248 / 255.0, 247 / 255.0, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for opaque diagonal gradient, centered mark, and subtle inner rim.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [41 / 255.0, 64 / 255.0, 165 / 255.0, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [13 / 255.0, 22 / 255.0, 78 / 255.0, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [5 / 255.0, 8 / 255.0, 42 / 255.0, 1.0])!,
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 100, y: 924),
        end: CGPoint(x: 924, y: 100),
        options: []
    )

    ctx.draw(logoCG, in: CGRect(x: 174, y: 174, width: 676, height: 676))

    // Keep the tile distinct against dark backgrounds.
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22])!)
    ctx.setLineWidth(8)
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG for \(pixels)px\n", stderr)
        exit(1)
    }
    return png
}

// Template images share the artwork’s alpha, without its colors or the Dock tile.
func templatePNG(white: CGFloat) throws -> Data {
    let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    guard
        let ctx = CGContext(
            data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.clip(to: bounds, mask: logoCG)
    ctx.setFillColor(CGColor(gray: white, alpha: 1))
    ctx.fill(bounds)
    guard let image = ctx.makeImage(),
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    return png
}

let templateName = "account-switcher-logo.png"
let template = try templatePNG(white: 0)
try template.write(to: assetsURL.appendingPathComponent(templateName))
try template.write(to: rootURL.appendingPathComponent("Sources/CodexAccountSwitcher/Resources/\(templateName)"))
try templatePNG(white: 1).write(to: assetsURL.appendingPathComponent("account-switcher-logo-white.png"))

let masterPNG = renderIcon(pixels: 1024)
try masterPNG.write(to: masterPNGURL)

let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("codex-account-switcher-icon-\(UUID().uuidString)", isDirectory: true)
let iconsetDir = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let iconsetSpecs: [(String, Int)] = [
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

var renderedBySize: [Int: Data] = [1024: masterPNG]
for (filename, pixels) in iconsetSpecs {
    let data = renderedBySize[pixels] ?? {
        let rendered = renderIcon(pixels: pixels)
        renderedBySize[pixels] = rendered
        return rendered
    }()
    try data.write(to: iconsetDir.appendingPathComponent(filename))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("iconutil failed with exit status \(iconutil.terminationStatus)\n", stderr)
    exit(iconutil.terminationStatus)
}

print("Generated \(masterPNGURL.path) and \(icnsURL.path)")
