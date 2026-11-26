// Generates the three 1024x1024 app icon PNGs (Any / Dark / Tinted) into the AppIcon asset set.
// Run from the repo root: swift tools/make_icon.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDirectory = "EventLog/Assets.xcassets/AppIcon.appiconset"
let size = 1024
let lineWidth: CGFloat = 64

struct Variant {
    let file: String
    let background: UInt32?   // nil = transparent
    let strokes: UInt32
    let slash: UInt32
    let gray: Bool
}

let variants = [
    Variant(file: "icon-any.png", background: 0xF3F3F5, strokes: 0x111114, slash: 0x5856D6, gray: false),
    Variant(file: "icon-dark.png", background: nil, strokes: 0xF2F2F7, slash: 0x7D7AFF, gray: false),
    Variant(file: "icon-tinted.png", background: nil, strokes: 0xFFFFFF, slash: 0xB4B4B8, gray: true),
]

func color(_ hex: UInt32, _ space: CGColorSpace) -> CGColor {
    let comps = [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255]
    if space.numberOfComponents == 1 { return CGColor(colorSpace: space, components: [comps[0], 1])! }
    return CGColor(colorSpace: space, components: comps + [1])!
}

func render(_ v: Variant) -> CGImage {
    let space = v.gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
    // Opaque background -> no alpha channel; otherwise keep alpha for the transparent variants.
    let info: UInt32 = v.background != nil ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let alpha = v.gray ? CGImageAlphaInfo.premultipliedLast.rawValue : info
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: alpha)!
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    if let bg = v.background {
        ctx.setFillColor(color(bg, space))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    }
    // Geometry is given with y down; flip into CoreGraphics' y-up space.
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: CGFloat(size) - y) }
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(color(v.strokes, space))
    for x: CGFloat in [288, 437, 587, 736] {
        ctx.move(to: p(x, 320)); ctx.addLine(to: p(x, 704)); ctx.strokePath()
    }
    ctx.setStrokeColor(color(v.slash, space))
    ctx.move(to: p(192, 640)); ctx.addLine(to: p(832, 384)); ctx.strokePath()
    return ctx.makeImage()!
}

for v in variants {
    let url = URL(fileURLWithPath: outputDirectory).appendingPathComponent(v.file)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, render(v), nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(url.path)") }
    print("wrote \(url.path)")
}
