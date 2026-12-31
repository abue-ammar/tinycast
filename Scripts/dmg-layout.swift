#!/usr/bin/env swift
// Dress a mounted, writable DMG volume as the installer window. Usage: dmg-layout.swift <volume> <app>
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("✗ \(message)\n".utf8))
    exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2 else { fail("usage: dmg-layout.swift <volume> <app>") }
let volume = URL(fileURLWithPath: arguments[0], isDirectory: true)
let appName = arguments[1]

enum Layout {
    // Keep 290 pt for the icons and labels even when Finder shows its 28 pt path bar.
    static let canvas = CGSize(width: 640, height: 328)
    static let iconRow: CGFloat = 148
    static let app = CGPoint(x: 152, y: iconRow)
    static let applications = CGPoint(x: canvas.width - app.x, y: iconRow)
    static let iconSize = 160.0
    static let textSize = 13.0
    static let titleBarHeight: CGFloat = 32
    static let windowOrigin = CGPoint(x: 200, y: 200)
}

enum Palette {
    static let paper = CGColor(srgbRed: 0.985, green: 0.98, blue: 1, alpha: 1)
    static let lavender = CGColor(srgbRed: 0.76, green: 0.68, blue: 1, alpha: 1)
    static let sky = CGColor(srgbRed: 0.67, green: 0.86, blue: 1, alpha: 1)
    static let rose = CGColor(srgbRed: 1, green: 0.79, blue: 0.92, alpha: 1)
    static let ink = CGColor(srgbRed: 0.12, green: 0.1, blue: 0.18, alpha: 1)
    static let secondary = CGColor(srgbRed: 0.36, green: 0.35, blue: 0.41, alpha: 1)
}

// MARK: - Background

func drawGradient(in context: CGContext) {
    let canvas = Layout.canvas
    context.setFillColor(Palette.paper)
    context.fill(CGRect(origin: .zero, size: canvas))

    func glow(_ color: CGColor, x: CGFloat, y: CGFloat, radiusX: CGFloat, radiusY: CGFloat) {
        guard let fade = color.copy(alpha: 0.18), let clear = color.copy(alpha: 0),
            let gradient = CGGradient(
                colorsSpace: context.colorSpace, colors: [color, fade, clear] as CFArray,
                locations: [0, 0.65, 1])
        else { fail("cannot create the background gradient") }
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: radiusX, y: radiusY)
        context.drawRadialGradient(
            gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        context.restoreGState()
    }

    glow(Palette.lavender, x: 0, y: 0, radiusX: 360, radiusY: 230)
    glow(Palette.rose, x: canvas.width, y: -32, radiusX: 320, radiusY: 210)
    glow(Palette.sky, x: 96, y: canvas.height + 32, radiusX: 390, radiusY: 160)
    glow(Palette.lavender, x: canvas.width, y: canvas.height + 28, radiusX: 440, radiusY: 196)
}

func drawInstruction(in context: CGContext) {
    let text = NSMutableAttributedString()
    func append(_ part: String, emphasized: Bool = false) {
        guard let font = CTFontCreateUIFontForLanguage(emphasized ? .emphasizedSystem : .system, 16, nil)
        else { fail("cannot load the system font") }
        text.append(
            NSAttributedString(
                string: part,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                        emphasized ? Palette.ink : Palette.secondary
                ]))
    }
    append("To install, drag ")
    append((appName as NSString).deletingPathExtension, emphasized: true)
    append(" to ")
    append("Applications", emphasized: true)

    let line = CTLineCreateWithAttributedString(text)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: ((Layout.canvas.width - width) / 2).rounded(), y: 50)
    CTLineDraw(line, context)
}

func drawChevrons(in context: CGContext) {
    context.setLineWidth(3)
    context.setLineCap(.round)
    for (index, gray) in [0.78, 0.51, 0.0].enumerated() {
        let x = Layout.canvas.width / 2 + CGFloat(index - 1) * 13
        let end = CGPoint(x: x - 3, y: Layout.iconRow + 8)
        context.setStrokeColor(gray: gray, alpha: 1)
        context.move(to: CGPoint(x: x - 3, y: Layout.iconRow - 8))
        context.addArc(
            tangent1End: CGPoint(x: x + 3, y: Layout.iconRow), tangent2End: end, radius: 2)
        context.addLine(to: end)
        context.strokePath()
    }
}

func renderBackground(scale: CGFloat) -> CGImage {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: Int(Layout.canvas.width * scale), height: Int(Layout.canvas.height * scale),
            bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { fail("cannot create a drawing context") }
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(x: 0, y: -Layout.canvas.height)

    drawGradient(in: context)
    drawInstruction(in: context)
    drawChevrons(in: context)

    guard let image = context.makeImage() else { fail("cannot render the background") }
    return image
}

func writeBackground(to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.tiff.identifier as CFString, 2, nil)
    else { fail("cannot write \(url.path)") }
    for scale in [1.0, 2.0] {
        CGImageDestinationAddImage(
            destination, renderBackground(scale: scale),
            [
                kCGImagePropertyDPIWidth: 72 * scale,
                kCGImagePropertyDPIHeight: 72 * scale,
                kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]
            ] as CFDictionary)
    }
    guard CGImageDestinationFinalize(destination) else { fail("cannot write \(url.path)") }
}

// MARK: - .DS_Store

extension Data {
    mutating func appendBigEndian(_ value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func appendCode(_ code: String) {
        precondition(code.utf8.count == 4, "a four-character code")
        append(contentsOf: Array(code.utf8))
    }
}

struct Record {
    enum Value {
        case long(UInt32)
        case blob(Data)
    }

    let file: String
    let code: String
    let value: Value

    var encoded: Data {
        var data = Data()
        data.appendBigEndian(UInt32(file.utf16.count))
        file.utf16.forEach { data.appendBigEndian($0) }
        data.appendCode(code)
        switch value {
        case .long(let number):
            data.appendCode("long")
            data.appendBigEndian(number)
        case .blob(let bytes):
            data.appendCode("blob")
            data.appendBigEndian(UInt32(bytes.count))
            data.append(bytes)
        }
        return data
    }
}

// Buddy-allocated blocks: allocator header at 0, tree header at 32, block table 2048, leaf 4096.
func storeData(_ records: [Record]) -> Data {
    let sorted = records.sorted { ($0.file.lowercased(), $0.code) < ($1.file.lowercased(), $1.code) }
    var leaf = Data()
    leaf.appendBigEndian(UInt32(0))
    leaf.appendBigEndian(UInt32(sorted.count))
    sorted.forEach { leaf.append($0.encoded) }
    guard leaf.count <= 4096 else { fail(".DS_Store records outgrow a single leaf") }

    var tree = Data()
    for field: UInt32 in [2, 0, UInt32(sorted.count), 1, 0x1000] { tree.appendBigEndian(field) }

    var table = Data()
    let blocks: [UInt32] = [2048 | 11, 32 | 5, 4096 | 12]
    table.appendBigEndian(UInt32(blocks.count))
    table.appendBigEndian(UInt32(0))
    for slot in 0..<256 { table.appendBigEndian(slot < blocks.count ? blocks[slot] : 0) }
    table.appendBigEndian(UInt32(1))
    table.append(4)
    table.appendCode("DSDB")
    table.appendBigEndian(UInt32(1))
    for order in 0..<32 {
        let isFree = (6...10).contains(order) || (13...30).contains(order)
        table.appendBigEndian(UInt32(isFree ? 1 : 0))
        if isFree { table.appendBigEndian(UInt32(1) << order) }
    }

    var header = Data()
    header.appendCode("Bud1")
    for field: UInt32 in [2048, 2048, 2048, 0x100C, 0, 0, 0] { header.appendBigEndian(field) }

    var file = Data(count: 4 + 8192)
    file.replaceSubrange(0..<4, with: [0, 0, 0, 1])
    for (offset, block) in [(0, header), (32, tree), (2048, table), (4096, leaf)] {
        file.replaceSubrange((4 + offset)..<(4 + offset + block.count), with: block)
    }
    return file
}

func plist(_ object: [String: Any]) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
}

func position(_ point: CGPoint) -> Data {
    var data = Data()
    data.appendBigEndian(UInt32(point.x))
    data.appendBigEndian(UInt32(point.y))
    data.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0, 0])
    return data
}

func windowRecords(background: URL) throws -> [Record] {
    let frame = CGRect(
        origin: Layout.windowOrigin,
        size: CGSize(
            width: Layout.canvas.width, height: Layout.canvas.height + Layout.titleBarHeight))
    let window: [String: Any] = [
        "WindowBounds":
            "{{\(Int(frame.minX)), \(Int(frame.minY))}, {\(Int(frame.width)), \(Int(frame.height))}}",
        "ShowToolbar": false, "ShowSidebar": false, "ContainerShowSidebar": false,
        "ShowStatusBar": false, "ShowPathbar": false, "ShowTabView": false
    ]
    let iconView: [String: Any] = [
        "viewOptionsVersion": 1, "arrangeBy": "none", "labelOnBottom": true,
        "iconSize": Layout.iconSize, "textSize": Layout.textSize, "gridSpacing": 100.0,
        "gridOffsetX": 0.0, "gridOffsetY": 0.0, "showItemInfo": false, "showIconPreview": true,
        "backgroundType": 2, "backgroundColorRed": 0.0, "backgroundColorGreen": 0.0,
        "backgroundColorBlue": 0.0
    ]
    return [
        Record(file: ".", code: "bwsp", value: .blob(try plist(window))),
        Record(file: ".", code: "icvp", value: .blob(try plist(iconView))),
        Record(
            file: ".", code: "pBBk",
            value: .blob(try background.bookmarkData(options: .withoutImplicitSecurityScope))),
        Record(file: ".", code: "vSrn", value: .long(1)),
        Record(file: "Applications", code: "Iloc", value: .blob(position(Layout.applications))),
        Record(file: appName, code: "Iloc", value: .blob(position(Layout.app)))
    ]
}

// MARK: - Main

do {
    let background = volume.appending(components: ".background", "background.tiff")
    try writeBackground(to: background)
    try storeData(try windowRecords(background: background)).write(
        to: volume.appending(component: ".DS_Store"))
} catch {
    fail("cannot lay out \(volume.path): \(error.localizedDescription)")
}
