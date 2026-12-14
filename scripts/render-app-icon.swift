// Renders the 1024px app icon. Usage: swift scripts/render-app-icon.swift Brightout/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let S = CGFloat(size)
// CoreGraphics origin is bottom-left; flip so we think top-down.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

ctx.setFillColor(rgb(0x09090B)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))

func glow(_ center: CGPoint, _ radius: CGFloat, _ color: UInt32, _ alpha: CGFloat) {
    let g = CGGradient(colorsSpace: cs, colors: [rgb(color, alpha), rgb(color, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}
glow(CGPoint(x: S * 0.08, y: S * 0.05), S * 0.95, 0x3A27D6, 0.85)
glow(CGPoint(x: S * 0.98, y: S * 0.12), S * 0.75, 0x0B7C86, 0.75)
glow(CGPoint(x: S * 0.5, y: S * 1.1), S * 0.6, 0x09090B, 1.0)

// Glyph: 3x3 dots, lit 6,4,2 (diagonal) + 5; dot 2 is the lime sun.
let grid = S * 0.56
let dot = grid / 4.2
let gap = (grid - dot * 3) / 2
let origin = CGPoint(x: (S - grid) / 2, y: (S - grid) / 2)
let lit: Set<Int> = [6, 4, 2, 5]
for row in 0..<3 {
    for col in 0..<3 {
        let index = row * 3 + col
        let rect = CGRect(x: origin.x + CGFloat(col) * (dot + gap), y: origin.y + CGFloat(row) * (dot + gap), width: dot, height: dot)
        if index == 2 {
            let c = CGPoint(x: rect.midX, y: rect.midY)
            glow(c, dot * 1.9, 0xC8FF3D, 0.55)
            ctx.setFillColor(rgb(0xC8FF3D))
            ctx.fillEllipse(in: rect)
        } else if lit.contains(index) {
            ctx.setFillColor(rgb(0xF5F4EF))
            ctx.fillEllipse(in: rect)
        } else {
            let inset = rect.insetBy(dx: dot * 0.1, dy: dot * 0.1)
            ctx.setFillColor(rgb(0xF5F4EF, 0.14))
            ctx.fillEllipse(in: inset)
        }
    }
}

// Light film grain so the gradient doesn't band.
var gen = SystemRandomNumberGenerator()
for _ in 0..<90_000 {
    let x = CGFloat(Int.random(in: 0..<size, using: &gen)), y = CGFloat(Int.random(in: 0..<size, using: &gen))
    ctx.setFillColor(rgb(Bool.random() ? 0xFFFFFF : 0x000000, 0.035))
    ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
}

let image = ctx.makeImage()!
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("ok")
