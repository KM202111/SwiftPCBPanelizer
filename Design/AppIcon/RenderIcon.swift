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
import ImageIO

/// EN: Report icon input, size and allocation failures as errors that identify the failed processing stage.
///
/// JA: アイコン生成の入力・サイズ・メモリ確保失敗を、処理位置の分かるエラーにする。
///
/// DE: Fehler bei Symboleingaben, Größen und Speicherreservierung mit Angabe des betroffenen Verarbeitungsschritts
///     melden.
enum IconError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let details):
            return "Icon generation failed: " + details
        }
    }
}

/// EN: Load the source PNG and require a square image, at most 8192 px per side, with alpha.
///
/// JA: 元PNGを読み込み、正方形・最大8192px・アルファ付きであることを確認する。
///
/// DE: Das Quell-PNG laden und ein quadratisches Bild mit Alphakanal und höchstens 8192 px pro Seite verlangen.
func loadMaster(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
        image.width == image.height,
        (1...8192).contains(image.width),
        [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
    else {
        throw IconError.invalid("Expected a square PNG with transparency: " + url.path)
    }
    return image
}

/// EN: Remove transparent padding before sizing the icon so the body reaches all four canvas edges.
///     Keep the rounded corner alpha; an empty image is an error. Alpha is measured in 0...255.
///
/// JA: サイズ展開前に外側の透過余白を除き、本体がキャンバスの四辺まで届くようにする。
///     角丸のアルファは保持し、空画像はエラーにする。アルファ値の単位は0...255。
///
/// DE: Transparente Außenränder vor der Größenanpassung entfernen, damit der Körper alle vier Bildränder erreicht.
///     Den Alphakanal der runden Ecken erhalten; ein leeres Bild ist ein Fehler. Alphawerte liegen bei 0...255.
func trimTransparentPadding(_ image: CGImage) throws -> CGImage {
    guard (1...8192).contains(image.width), (1...8192).contains(image.height),
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                | CGImageAlphaInfo.premultipliedLast.rawValue),
        let buffer = context.data
    else {
        throw IconError.invalid("Cannot inspect the icon's transparent bounds.")
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let pixels = buffer.assumingMemoryBound(to: UInt8.self)
    // EN: Inclusive pixel bounds of visible content; alpha 16 excludes near-invisible outer artifacts.
    // JA: 可視領域の両端を含むピクセル範囲。アルファ16未満のほぼ見えない外周ノイズは除外する。
    // DE: Inklusive Pixelgrenzen des sichtbaren Inhalts; Alpha unter 16 schließt fast unsichtbare Außenartefakte aus.
    let visibleAlpha: UInt8 = 16
    var minX = image.width
    var minY = image.height
    var maxX = -1
    var maxY = -1
    for y in 0..<image.height {
        for x in 0..<image.width {
            if pixels[y * context.bytesPerRow + x * 4 + 3] >= visibleAlpha {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
    }
    guard maxX >= minX, maxY >= minY,
        let normalized = context.makeImage(),
        let cropped = normalized.cropping(
            to: CGRect(
                x: minX, y: minY,
                width: maxX - minX + 1, height: maxY - minY + 1)),
        cropped.width > 0, cropped.height > 0
    else {
        throw IconError.invalid("The icon contains no visible pixels.")
    }
    print("Trimmed transparent padding: \(image.width)x\(image.height) -> \(cropped.width)x\(cropped.height)")
    return cropped
}

/// EN: Return a transparent sRGB canvas at the specified pixel dimensions. Reject invalid sizes before drawing.
///
/// JA: 指定ピクセル数の透過sRGBキャンバスを返す。異常なサイズは描画前に拒否する。
///
/// DE: Eine transparente sRGB-Zeichenfläche mit den angegebenen Pixelmaßen zurückgeben. Ungültige Größen vor dem
///     Zeichnen ablehnen.
func bitmap(width: Int, height: Int) throws -> CGContext {
    guard (1...4096).contains(width), (1...4096).contains(height),
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
        throw IconError.invalid("Cannot allocate the requested sRGB bitmap.")
    }
    return context
}

/// EN: Encode the drawing as PNG. Report empty images or encoding failures instead of silently saving them.
///
/// JA: 描画結果をPNGへ変換する。空の画像やエンコード失敗を黙って保存しない。
///
/// DE: Die Zeichnung als PNG kodieren. Leere Bilder oder Kodierungsfehler melden, statt sie stillschweigend zu
///     speichern.
func png(_ context: CGContext) throws -> Data {
    guard let image = context.makeImage(),
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
        !data.isEmpty
    else {
        throw IconError.invalid("PNG encoding failed.")
    }
    return data
}

/// EN: Downscale using source as the sole master. Preserve consistency across all ten sizes without regenerating
///     artwork.
///
/// JA: sourceを唯一のマスターとして縮小する。絵柄を再生成せず、10サイズ間の一貫性を保つ。
///
/// DE: source als einzige Vorlage zum Verkleinern nutzen. Ohne Neugenerierung der Gestaltung Konsistenz über alle
///     zehn Größen erhalten.
func renderPNG(master: CGImage, pixels: Int) throws -> Data {
    let context = try bitmap(width: pixels, height: pixels)
    context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.interpolationQuality = .high
    context.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    return try png(context)
}

/// EN: Draw a rounded region in the proof image. Coordinates and dimensions use pixels within the proof canvas.
///
/// JA: 確認画像の角丸領域を描く。座標・寸法は確認キャンバス内のpixel単位。
///
/// DE: Einen abgerundeten Bereich im Vorschaubild zeichnen. Koordinaten und Abmessungen sind Pixel der
///     Vorschauzeichenfläche.
func tile(_ context: CGContext, _ rect: CGRect, radius: CGFloat, color: NSColor) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.setFillColor(color.cgColor)
    context.addPath(path)
    context.fillPath()
}

/// EN: Composite the image upright onto the proof canvas with its downward Y axis.
///
/// JA: Y軸を下向きにした確認キャンバスへ画像を正立で合成する。
///
/// DE: Das Bild aufrecht in die Vorschauzeichenfläche mit nach unten gerichteter Y-Achse einsetzen.
func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

/// EN: Composite the finished icon at actual 40/64/100 px into light/dark wallpaper and Dock mockups. Use a 1:1 pixel
///     scale to inspect outlines and recognition, without magnification.
///
/// JA: 完成アイコンを実際の40/64/100pxで、明暗の壁紙とDockの中へ合成する。 拡大図ではなく、ピクセル等倍で輪郭と面付けの識別性を確認するための画像。
///
/// DE: Das fertige Symbol mit tatsächlichen 40/64/100 px in helle und dunkle Hintergrund- und Dock-Mockups einsetzen.
///     Konturen und Erkennbarkeit im Pixelmaßstab 1:1 ohne Vergrößerung prüfen.
func renderDockPreview(master: CGImage) throws -> Data {
    let width = 1000
    let height = 780
    let context = try bitmap(width: width, height: height)
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(NSColor(calibratedWhite: 0.96, alpha: 1).cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    defer { NSGraphicsContext.restoreGraphicsState() }

    /// EN: Draw labels only in the proof image, not in PNGs bundled with the app.
    ///
    /// JA: ラベルは確認画像だけに描く。アプリへ組み込むPNGには含めない。
    ///
    /// DE: Beschriftungen nur im Vorschaubild zeichnen, nicht in den mit der App ausgelieferten PNGs.
    func label(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor) {
        (text as NSString).draw(
            at: CGPoint(x: x, y: y),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color,
            ])
    }

    label("SwiftPCBPanelizer", x: 32, y: 18, size: 25, color: .black)
    label("Actual pixel size / macOS Dock", x: 32, y: 56, size: 15, color: .darkGray)
    for theme in 0..<2 {
        let left = CGFloat(24 + theme * 500)
        let dark = theme == 1
        let foreground: NSColor = dark ? .white : .darkGray
        tile(
            context, CGRect(x: left, y: 100, width: 452, height: 656), radius: 28,
            color: NSColor(calibratedWhite: dark ? 0.13 : 0.88, alpha: 1))
        label(dark ? "Dark wallpaper" : "Light wallpaper", x: left + 24, y: 122, size: 16, color: foreground)
        for (row, pixels) in [40, 64, 100].enumerated() {
            let size = CGFloat(pixels)
            let top = CGFloat(190 + row * 180)
            label(String(pixels) + " px", x: left + 24, y: top - 16, size: 14, color: foreground)
            let dockWidth = 3 * size + 64
            let dockLeft = left + (452 - dockWidth) / 2
            tile(
                context, CGRect(x: dockLeft, y: top + 24, width: dockWidth, height: size + 28), radius: 20,
                color: NSColor(calibratedWhite: dark ? 0.30 : 0.98, alpha: 1))
            let first = dockLeft + 16
            let iconY = top + 38
            // EN: Use neighboring shapes to compare sizes, without using existing app icons.
            // JA: 隣の図形はサイズの比較用。既存アプリのアイコンは使用しない。
            // DE: Benachbarte Formen zum Größenvergleich verwenden, ohne Symbole bestehender Apps zu verwenden.
            tile(
                context,
                CGRect(x: first + size * 0.07, y: iconY + size * 0.07, width: size * 0.86, height: size * 0.86),
                radius: size * 0.20, color: NSColor(calibratedRed: 0.22, green: 0.62, blue: 0.88, alpha: 1))
            tile(
                context,
                CGRect(x: first + size * 0.24, y: iconY + size * 0.34, width: size * 0.52, height: size * 0.35),
                radius: size * 0.05, color: NSColor(calibratedRed: 0.82, green: 0.94, blue: 1, alpha: 1))
            let data = try renderPNG(master: master, pixels: pixels)
            guard let image = NSBitmapImageRep(data: data)?.cgImage else {
                throw IconError.invalid("Cannot decode the preview icon.")
            }
            let iconX = first + size + 16
            drawImage(image, in: CGRect(x: iconX, y: iconY, width: size, height: size), context: context)
            tile(
                context,
                CGRect(
                    x: iconX + size + 16 + size * 0.07, y: iconY + size * 0.07, width: size * 0.86, height: size * 0.86),
                radius: size * 0.20, color: NSColor(calibratedRed: 0.18, green: 0.24, blue: 0.29, alpha: 1))
        }
    }
    return try png(context)
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let design = root.appendingPathComponent("Design/AppIcon")
let catalog = root.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset")
let master = try trimTransparentPadding(loadMaster(design.appendingPathComponent("SwiftPCBPanelizer-source.png")))
try renderPNG(master: master, pixels: 1024).write(
    to: design.appendingPathComponent("SwiftPCBPanelizer-1024.png"), options: .atomic)
try renderDockPreview(master: master).write(
    to: design.appendingPathComponent("SwiftPCBPanelizer-Dock-preview.png"), options: .atomic)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_" + String(size) + "x" + String(size) + suffix + ".png"
        try renderPNG(master: master, pixels: size * scale).write(
            to: catalog.appendingPathComponent(name), options: .atomic)
    }
}
// EN: Bundle a regular image asset for direct loading, independently of Finder/Launch Services icon caches.
// JA: FinderやLaunch Servicesのアイコンキャッシュを介さず読み込める、通常の画像アセットも同梱する。
// DE: Zusätzlich eine normale Bildressource für direktes Laden ohne Finder-/Launch-Services-Symbolcache bereitstellen.
let artwork = root.appendingPathComponent("Resources/Assets.xcassets/PanelizerArtwork.imageset")
try FileManager.default.createDirectory(at: artwork, withIntermediateDirectories: true)
for scale in [1, 2] {
    let filename = "PanelizerArtwork" + (scale == 2 ? "@2x" : "") + ".png"
    try renderPNG(master: master, pixels: 512 * scale).write(
        to: artwork.appendingPathComponent(filename), options: .atomic)
}
let artworkContents = """
    {
      "images": [
        { "filename": "PanelizerArtwork.png", "idiom": "mac", "scale": "1x" },
        { "filename": "PanelizerArtwork@2x.png", "idiom": "mac", "scale": "2x" }
      ],
      "info": { "author": "xcode", "version": 1 }
    }
    """
try Data(artworkContents.utf8).write(to: artwork.appendingPathComponent("Contents.json"), options: .atomic)
print("Updated 10 macOS icon slots, sidebar/Dock artwork and the 40/64/100 px preview.")
