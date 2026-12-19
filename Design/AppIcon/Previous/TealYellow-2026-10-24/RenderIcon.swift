// SPDX-License-Identifier: MIT
/*
MIT License

Copyright (c) 2026 SwiftPCBPanelizer contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/

import AppKit

// Run from the project root: swift Design/AppIcon/RenderIcon.swift
// The SVG and all PNG sizes share the geometry and palette below.
struct IconCanvas {
    var shapes: [String] = []
    var definitions: [String] = []
    let context: CGContext?

    private func color(_ hex: String, alpha: CGFloat = 1) -> CGColor {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [
            CGFloat((value >> 16) & 255) / 255,
            CGFloat((value >> 8) & 255) / 255,
            CGFloat(value & 255) / 255, alpha
        ])!
    }

    mutating func rectangle(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                            radius: CGFloat = 0, fill: String, bottom: String? = nil,
                            shadow: (offset: CGFloat, blur: CGFloat, opacity: CGFloat)? = nil) {
        let identifier = "shape\(shapes.count)"
        var paint = fill
        if let bottom {
            definitions.append("<linearGradient id=\"\(identifier)\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"><stop stop-color=\"\(fill)\"/><stop offset=\"1\" stop-color=\"\(bottom)\"/></linearGradient>")
            paint = "url(#\(identifier))"
        }
        var filter = ""
        if let shadow {
            definitions.append("<filter id=\"\(identifier)Shadow\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\" color-interpolation-filters=\"sRGB\"><feDropShadow dx=\"0\" dy=\"\(shadow.offset)\" stdDeviation=\"\(shadow.blur / 2)\" flood-color=\"#164F43\" flood-opacity=\"\(shadow.opacity)\"/></filter>")
            filter = " filter=\"url(#\(identifier)Shadow)\""
        }
        shapes.append("<rect x=\"\(x)\" y=\"\(y)\" width=\"\(width)\" height=\"\(height)\" rx=\"\(radius)\" fill=\"\(paint)\"\(filter)/>")
        guard let context else { return }
        let outline = CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        if let shadow {
            // Shadow offsets use the unflipped bitmap coordinate system.
            let pixelScale = abs(context.ctm.a)
            context.setShadow(offset: CGSize(width: 0, height: -shadow.offset * pixelScale), blur: shadow.blur * pixelScale,
                              color: color("#164F43", alpha: shadow.opacity))
        }
        context.setFillColor(color(bottom ?? fill))
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()
        if let bottom {
            context.saveGState()
            context.addPath(outline)
            context.clip()
            let colors = [color(fill), color(bottom)] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: CGPoint(x: x, y: y), end: CGPoint(x: x, y: y + height), options: [])
            context.restoreGState()
        }
    }

    mutating func circle(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, fill: String) {
        shapes.append("<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(radius)\" fill=\"\(fill)\"/>")
        context?.setFillColor(color(fill))
        context?.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    mutating func trace(_ points: [CGPoint], width: CGFloat, stroke: String) {
        let coordinates = points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
        shapes.append("<polyline points=\"\(coordinates)\" fill=\"none\" stroke=\"\(stroke)\" stroke-width=\"\(width)\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
        context?.setStrokeColor(color(stroke))
        context?.setLineWidth(width)
        context?.setLineCap(.round)
        context?.setLineJoin(.round)
        context?.addLines(between: points)
        context?.strokePath()
    }
}

func drawIcon(context: CGContext? = nil) -> String {
    var canvas = IconCanvas(context: context)
    let ivory = "#FFF9EA"
    let teal = "#118F7D"

    canvas.rectangle(64, 64, 896, 896, radius: 200, fill: "#FFFCF2", bottom: "#F3ECDA",
                     shadow: (14, 22, 0.12))

    // Two boards are the only foreground objects. Their attachment tabs are
    // part of the board silhouette; one bold circuit motif identifies each PCB.
    for y: CGFloat in [356, 636] {
        canvas.rectangle(464, y, 96, 32, radius: 8, fill: teal)
    }
    for index in 0..<2 {
        let x = CGFloat(208 + index * 328)
        let y: CGFloat = 248
        let top = index == 0 ? "#2DC5A5" : "#FFE49D"
        let bottom = index == 0 ? "#15A18A" : "#FFCB68"
        let ink = index == 0 ? ivory : teal
        canvas.rectangle(x, y, 280, 528, radius: 40, fill: top, bottom: bottom,
                         shadow: (10, 20, 0.14))
        let start = CGPoint(x: x + 72, y: y + 400)
        let end = CGPoint(x: x + 208, y: y + 128)
        canvas.trace([start, CGPoint(x: x + 136, y: y + 336),
                      CGPoint(x: x + 136, y: y + 128), end], width: 28, stroke: ink)
        canvas.circle(start.x, start.y, radius: 30, fill: ink)
        canvas.circle(end.x, end.y, radius: 30, fill: ink)
        canvas.circle(start.x, start.y, radius: 10, fill: bottom)
        canvas.circle(end.x, end.y, radius: 10, fill: top)
    }

    return """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024" role="img" aria-labelledby="title description">
      <title id="title">SwiftPCBPanelizer</title>
      <desc id="description">Two connected circuit boards in teal and warm yellow on an ivory tile, with soft shadows and gentle color gradients.</desc>
      <defs>\(canvas.definitions.joined(separator: "\n"))</defs>
      \(canvas.shapes.joined(separator: "\n  "))
    </svg>

    """
}

func renderPNG(size: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(size))
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: -scale)
    context.setShouldAntialias(true)
    _ = drawIcon(context: context)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

// Wallpaper and Dock mockups use the finished icon at actual 40/64/100 px sizes.
// The two neighboring tiles provide visual context without using other apps' art.
func renderDockPreview() -> Data {
    let width = 1000, height = 780
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(NSColor(calibratedWhite: 0.97, alpha: 1).cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    func label(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor) {
        (string as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color
        ])
    }
    label("SwiftPCBPanelizer", x: 36, y: 22, size: 25, color: .labelColor)
    label("macOS Dock · 40 / 64 / 100 px", x: 36, y: 60, size: 15, color: .secondaryLabelColor)
    var canvas = IconCanvas(context: context)
    for theme in 0..<2 {
        let left = CGFloat(24 + theme * 500)
        let dark = theme == 1
        canvas.rectangle(left, 104, 452, 652, radius: 28,
                         fill: dark ? "#183C51" : "#BDE6E9",
                         bottom: dark ? "#5A5579" : "#F3D6B5")
        label(dark ? "Dark wallpaper" : "Light wallpaper", x: left + 24, y: 126,
              size: 16, color: dark ? .white : NSColor(calibratedRed: 0.10, green: 0.27, blue: 0.30, alpha: 1))
        for (row, pixels) in [40, 64, 100].enumerated() {
            let size = CGFloat(pixels)
            let top = CGFloat(200 + row * 180)
            label("\(pixels) px", x: left + 24, y: top - 12, size: 14,
                  color: dark ? .white : NSColor(calibratedWhite: 0.25, alpha: 1))
            let dockWidth = 3 * size + 64
            let dockLeft = left + (452 - dockWidth) / 2
            canvas.rectangle(dockLeft, top + 24, dockWidth, size + 28, radius: 20,
                             fill: dark ? "#82949F" : "#F1F2E9")
            let iconY = top + 38
            let first = dockLeft + 16
            canvas.rectangle(first + size * 0.07, iconY + size * 0.07, size * 0.86, size * 0.86,
                             radius: size * 0.20, fill: "#74C6F4", bottom: "#4DA7E3")
            canvas.rectangle(first + size * 0.24, iconY + size * 0.34, size * 0.52, size * 0.35,
                             radius: size * 0.05, fill: "#D7F2FF")
            let iconX = first + size + 16
            let image = NSBitmapImageRep(data: renderPNG(size: pixels))!.cgImage!
            context.saveGState()
            context.translateBy(x: iconX, y: iconY + size)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            context.restoreGState()
            let last = iconX + size + 16
            canvas.rectangle(last + size * 0.07, iconY + size * 0.07, size * 0.86, size * 0.86,
                             radius: size * 0.20, fill: "#344957")
            canvas.trace([CGPoint(x: last + size * 0.28, y: iconY + size * 0.36),
                          CGPoint(x: last + size * 0.42, y: iconY + size * 0.50),
                          CGPoint(x: last + size * 0.28, y: iconY + size * 0.64)],
                         width: max(2, size * 0.045), stroke: "#F4F7F6")
            canvas.trace([CGPoint(x: last + size * 0.51, y: iconY + size * 0.64),
                          CGPoint(x: last + size * 0.70, y: iconY + size * 0.64)],
                         width: max(2, size * 0.045), stroke: "#F4F7F6")
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let design = root.appendingPathComponent("Design/AppIcon")
let catalog = root.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset")
try Data(drawIcon().utf8).write(to: design.appendingPathComponent("SwiftPCBPanelizer.svg"))
try renderPNG(size: 1024).write(to: design.appendingPathComponent("SwiftPCBPanelizer-1024.png"))
try renderDockPreview().write(to: design.appendingPathComponent("SwiftPCBPanelizer-Dock-preview.png"))
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        try renderPNG(size: size * scale).write(to: catalog.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
print("Created SVG master and all 10 macOS icon sizes.")
