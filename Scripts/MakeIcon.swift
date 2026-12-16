// From the project root: swift Scripts/MakeIcon.swift Resources
// Render LingoWave's two directional waves at each native scale.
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

// The upper wave and its half-turn form one mark. Keep the gap open at 16 px.
private func waveMark(_ size: Int) -> CGPath {
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: 252, y: 443))
    wave.addCurve(to: CGPoint(x: 506, y: 391),
                  control1: CGPoint(x: 349, y: 270), control2: CGPoint(x: 428, y: 307))
    let tip = CGPoint(x: 728, y: 276)
    wave.addCurve(to: tip, control1: CGPoint(x: 586, y: 477), control2: CGPoint(x: 664, y: 406))
    wave.move(to: CGPoint(x: 597, y: 320))
    wave.addLine(to: tip)
    wave.addLine(to: CGPoint(x: 771, y: 407))

    let pair = CGMutablePath()
    pair.addPath(wave)
    pair.addPath(wave, transform: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1024, ty: 1024))
    return pair.copy(strokingWithWidth: size < 64 ? 86 : 81,
                     lineCap: .round, lineJoin: .round, miterLimit: 1)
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
    g.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 24 * scale, color: color(0x1A1347, 0.28))
    g.setFillColor(color(0x5854E9))
    g.addPath(face)
    g.fillPath()
    g.restoreGState()

    g.saveGState()
    g.addPath(face)
    g.clip()
    gradient([color(0x9D86FF), color(0x5854E9), color(0x4332C8)], at: [0, 0.52, 1],
             from: CGPoint(x: 176, y: 893), to: CGPoint(x: 794, y: 124))
    gradient([color(0xFFFFFF, 0.24), color(0xFFFFFF, 0.0), color(0x201872, 0.0), color(0x171065, 0.17)],
             at: [0, 0.18, 0.80, 1], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
    g.setLineWidth(8)
    g.setStrokeColor(color(0xFFFFFF, 0.20))
    g.addPath(face)
    g.strokePath()
    g.restoreGState()

    g.translateBy(x: 0, y: 1024)
    g.scaleBy(x: 1, y: -1)
    let mark = waveMark(size)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 14 * scale, color: color(0x281076, 0.28))
    g.setFillColor(color(0xFFFFFF))
    g.addPath(mark)
    g.fillPath()
    g.restoreGState()

    g.saveGState()
    g.addPath(mark)
    g.clip()
    gradient([color(0xFFC196), color(0xFFFFFF), color(0xFFFFFF), color(0xCCC7FF)],
             at: [0, 0.20, 0.62, 1], from: CGPoint(x: 776, y: 240), to: CGPoint(x: 243, y: 777))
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
    guard sizes == Set(images.keys) else { throw CocoaError(.fileReadCorruptFile) }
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
