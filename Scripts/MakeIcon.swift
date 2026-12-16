// From the project root: swift Scripts/MakeIcon.swift Resources
// Draw the same four bars used in the desktop product mark at each native scale.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
private let files = FileManager.default

private func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let rgb = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: sRGB, components: rgb + [alpha])!
}

private func canvas(_ side: Int) -> CGContext {
    CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
              bytesPerRow: side * 4, space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// A continuous curve joins flat edges to avoid sharp changes of curvature.
private func facePath() -> CGPath {
    let path = CGMutablePath()
    for step in 0..<4 {
        let tx = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: -CGFloat(step) * .pi / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(tx)
        }
        if step == 0 { path.move(to: point(0, 412)) }
        path.addLine(to: point(161, 412))
        path.addCurve(to: point(363, 363), control1: point(284, 412), control2: point(321, 405))
        path.addCurve(to: point(412, 161), control1: point(405, 321), control2: point(412, 284))
        path.addLine(to: point(412, 0))
    }
    path.closeSubpath()
    return path
}

private func render(_ size: Int) -> CGImage {
    let supersample = size <= 64 ? 8 : (size <= 256 ? 4 : 2)
    let scale = CGFloat(size * supersample) / 1024
    let g = canvas(size * supersample)
    g.scaleBy(x: scale, y: scale)
    let face = facePath()

    func gradient(_ colors: [CGColor], at stops: [CGFloat], from: CGPoint, to: CGPoint) {
        let ramp = CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: stops)!
        g.drawLinearGradient(ramp, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 24 * scale, color: color(0x091B53, 0.28))
    g.setFillColor(color(0x254AE0))
    g.addPath(face)
    g.fillPath()
    g.restoreGState()

    g.saveGState()
    g.addPath(face)
    g.clip()
    gradient([color(0x559EFF), color(0x285AF6), color(0x5D59ED)], at: [0, 0.60, 1],
             from: CGPoint(x: 116, y: 924), to: CGPoint(x: 910, y: 100))
    gradient([color(0xFFFFFF, 0.23), color(0xFFFFFF, 0.0), color(0x1822A8, 0.0), color(0x1822A8, 0.18)],
             at: [0, 0.13, 0.86, 1], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
    g.setLineWidth(8)
    g.setStrokeColor(color(0xFFFFFF, 0.22))
    g.addPath(face)
    g.strokePath()
    g.restoreGState()

    let unit: CGFloat = 824 / 34
    let width = (size <= 32 ? 3.6 : 3.2) * unit
    let shape = CGMutablePath()
    for i in 0..<4 {
        let height: CGFloat = [10, 18, 18, 10][i] * unit
        let x = 512 + (CGFloat(i) - 1.5) * 5.8 * unit
        let y = 512 + [0, 2, -2, 0][i] * unit
        let rect = CGRect(x: -width/2, y: -height/2, width: width, height: height)
        let tx = CGAffineTransform(a: 1, b: tan(.pi / 10), c: 0, d: 1, tx: x, ty: y)
        shape.addRoundedRect(in: rect, cornerWidth: width/2, cornerHeight: width/2, transform: tx)
    }
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -6 * scale), blur: 10 * scale, color: color(0x0A2B9B, 0.23))
    g.setFillColor(color(0xFFFFFF))
    g.addPath(shape)
    g.fillPath()
    g.restoreGState()

    let output = canvas(size)
    output.interpolationQuality = .high
    output.draw(g.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    return output.makeImage()!
}

// ICNS stores tagged image representations with a big-endian length including
// the eight-byte tag+length header. Modern macOS accepts lossless PNG payloads.
private func png(_ size: Int) throws -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(dest, render(size), nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
}

private func chunk(_ tag: String, contents: Data) -> Data {
    var result = Data(tag.utf8)
    let size = UInt32(8 + contents.count).bigEndian
    withUnsafeBytes(of: size) { result.append(contentsOf: $0) }
    result.append(contents)
    return result
}

private func makeIcon(in folder: URL) throws {
    let representations = [
        ("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
        ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)
    ]
    var images = [Int: Data]()
    var parts = Data()
    for (key, side) in representations {
        if images[side] == nil { images[side] = try png(side) }
        parts.append(chunk(key, contents: images[side]!))
    }
    let file = chunk("icns", contents: parts)
    let iconType = UTType.icns.identifier as CFString
    guard let source = CGImageSourceCreateWithData(file as CFData, nil),
          CGImageSourceGetType(source) == iconType else { throw CocoaError(.fileReadCorruptFile) }
    var sizes = Set<Int>()
    for index in 0..<CGImageSourceGetCount(source) {
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
              image.width == image.height, image.alphaInfo != .none else { throw CocoaError(.fileReadCorruptFile) }
        sizes.insert(image.width)
    }
    print("ImageIO decoded \(CGImageSourceGetCount(source)) representations at sizes \(sizes.sorted())")
    guard sizes.contains(1024) else { throw CocoaError(.fileReadCorruptFile) }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try file.write(to: folder.appendingPathComponent("AppIcon.icns"), options: .atomic)
    try images[1024]!.write(to: folder.appendingPathComponent("AppIcon.png"), options: .atomic)
}

do {
    let path = CommandLine.arguments.dropFirst().first ?? "Resources"
    try makeIcon(in: URL(fileURLWithPath: path, isDirectory: true))
} catch {
    FileHandle.standardError.write(Data("Icon generation failed: \(error)\n".utf8))
    exit(1)
}
