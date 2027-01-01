//
//  generate_icon.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit
import Foundation

// Generates the TrafficLens app icon: a dark teal rounded square with a
// magnifying lens containing a request arrow and a response arrow.
// Usage: swift generate_icon.swift <output-directory>

/// Directory the icon files are written to, taken from the first argument or
/// the current working directory.
let outputDirectory = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    : URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

/// Draws the TrafficLens icon at the given size.
/// - Parameter size: Width and height of the image in points.
/// - Returns: The rendered icon image.
func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let context = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }
    context.setShouldAntialias(true)
    let scale = size / 1024.0

    // Background
    let backgroundRect = NSRect(x: 40 * scale, y: 40 * scale, width: 944 * scale, height: 944 * scale)
    let background = NSBezierPath(roundedRect: backgroundRect, xRadius: 210 * scale, yRadius: 210 * scale)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.06, green: 0.13, blue: 0.26, alpha: 1.0),
        NSColor(calibratedRed: 0.04, green: 0.38, blue: 0.52, alpha: 1.0)
    ])!
    gradient.draw(in: background, angle: -50)

    // Subtle inner highlight
    let highlight = NSBezierPath(roundedRect: backgroundRect.insetBy(dx: 18 * scale, dy: 18 * scale), xRadius: 195 * scale, yRadius: 195 * scale)
    NSColor(calibratedWhite: 1, alpha: 0.08).setStroke()
    highlight.lineWidth = 10 * scale
    highlight.stroke()

    // Lens
    let lensRect = NSRect(x: 230 * scale, y: 330 * scale, width: 430 * scale, height: 430 * scale)
    let lens = NSBezierPath(ovalIn: lensRect)
    NSColor(calibratedWhite: 1, alpha: 0.96).setStroke()
    lens.lineWidth = 46 * scale
    lens.stroke()

    // Lens glass tint
    let glass = NSBezierPath(ovalIn: lensRect.insetBy(dx: 30 * scale, dy: 30 * scale))
    NSColor(calibratedRed: 0.55, green: 0.92, blue: 0.98, alpha: 0.14).setFill()
    glass.fill()

    // Handle
    let handle = NSBezierPath()
    handle.move(to: NSPoint(x: 600 * scale, y: 360 * scale))
    handle.line(to: NSPoint(x: 790 * scale, y: 170 * scale))
    handle.lineWidth = 62 * scale
    handle.lineCapStyle = .round
    NSColor(calibratedWhite: 1, alpha: 0.96).setStroke()
    handle.stroke()

    // Request arrow (top, pointing right)
    let arrowColor = NSColor(calibratedRed: 0.45, green: 0.95, blue: 0.85, alpha: 1.0)
    arrowColor.setStroke()
    arrowColor.setFill()
    let topArrow = NSBezierPath()
    topArrow.move(to: NSPoint(x: 330 * scale, y: 590 * scale))
    topArrow.line(to: NSPoint(x: 560 * scale, y: 590 * scale))
    topArrow.lineWidth = 34 * scale
    topArrow.lineCapStyle = .round
    topArrow.stroke()
    let topHead = NSBezierPath()
    topHead.move(to: NSPoint(x: 600 * scale, y: 590 * scale))
    topHead.line(to: NSPoint(x: 520 * scale, y: 650 * scale))
    topHead.line(to: NSPoint(x: 520 * scale, y: 530 * scale))
    topHead.close()
    topHead.fill()

    // Response arrow (bottom, pointing left)
    let bottomArrow = NSBezierPath()
    bottomArrow.move(to: NSPoint(x: 560 * scale, y: 470 * scale))
    bottomArrow.line(to: NSPoint(x: 330 * scale, y: 470 * scale))
    bottomArrow.lineWidth = 34 * scale
    bottomArrow.lineCapStyle = .round
    bottomArrow.stroke()
    let bottomHead = NSBezierPath()
    bottomHead.move(to: NSPoint(x: 290 * scale, y: 470 * scale))
    bottomHead.line(to: NSPoint(x: 370 * scale, y: 530 * scale))
    bottomHead.line(to: NSPoint(x: 370 * scale, y: 410 * scale))
    bottomHead.close()
    bottomHead.fill()

    image.unlockFocus()
    return image
}

/// Renders an image into PNG data at a square pixel size.
/// - Parameters:
///   - image: The image to rasterise.
///   - pixelSize: Width and height of the output in pixels.
/// - Returns: The PNG data, or `nil` when the bitmap or encoding could not be created.
func pngData(from image: NSImage, pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

/// File name and pixel size of each icon variant to write.
let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

/// The 1024-point master image every icon variant is rendered from.
let master = drawIcon(size: 1024)
for entry in sizes {
    guard let data = pngData(from: master, pixelSize: entry.pixels) else {
        fatalError("Could not render \(entry.name)")
    }
    try data.write(to: outputDirectory.appendingPathComponent(entry.name))
}
print("Wrote \(sizes.count) icon files to \(outputDirectory.path)")
