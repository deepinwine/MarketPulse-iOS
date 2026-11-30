// Draws the app icon from frontend/public/icon.svg at the single size iOS needs, without the rounded
// corners the home screen applies itself.
// Run: swift scripts/make-icon.swift <output.png>
import AppKit

let side = 1024
let scale = CGFloat(side) / 192
let out = URL(fileURLWithPath: CommandLine.arguments[1])
guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Could not create the bitmap")
}

context.setFillColor(CGColor(srgbRed: 0x10 / 255, green: 0x33 / 255, blue: 0x31 / 255, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: side, height: side))

// Core Graphics measures from the bottom, the SVG from the top.
let line = [(34, 110), (61, 110), (79, 65), (107, 137), (127, 95), (158, 95)]
    .map { CGPoint(x: CGFloat($0.0) * scale, y: CGFloat(192 - $0.1) * scale) }
context.setStrokeColor(CGColor(srgbRed: 0x2e / 255, green: 0xe2 / 255, blue: 0xb4 / 255, alpha: 1))
context.setLineWidth(11 * scale)
context.setLineCap(.round)
context.setLineJoin(.round)
context.addLines(between: line)
context.strokePath()

guard let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the PNG")
}
try png.write(to: out)
