import AppKit

// Draw from the same paths at every scale, including the monochrome menu glyph.
func render(_ pixels: Int, _ path: String, menu: Bool = false, mark: Bool = false) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    g.scaleBy(x: scale, y: scale)
    func color(_ hex: Int) -> CGColor {
        CGColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    if menu || mark {
        if mark {
            g.setFillColor(color(0))
            g.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        }
        g.translateBy(x: -205, y: -205)
        g.scaleBy(x: 1.4, y: 1.4)
    } else {
        let tile = CGPath(roundedRect: CGRect(x: 92, y: 92, width: 840, height: 840),
                          cornerWidth: 196, cornerHeight: 196, transform: nil)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 24 * scale,
                    color: color(0x111634).copy(alpha: 0.32))
        g.addPath(tile)
        g.fillPath()
        g.restoreGState()
        g.addPath(tile)
        g.clip()
        let colors = [color(0x6146ee), color(0x3327a6), color(0x131441)] as CFArray
        let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.55, 1])!
        g.drawLinearGradient(gradient, start: CGPoint(x: 155, y: 930), end: CGPoint(x: 732, y: 96), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.addPath(tile)
        g.setLineWidth(10)
        g.setStrokeColor(color(0xffffff).copy(alpha: 0.2)!)
        g.strokePath()
    }
    let ink = color(menu ? 0 : 0xffffff)
    g.setLineCap(.round)
    g.setLineJoin(.round)
    g.setLineWidth(menu ? 89 : 82)
    g.setStrokeColor(ink)
    g.move(to: CGPoint(x: 226, y: 521))
    g.addLine(to: CGPoint(x: 280, y: 521))
    g.addLine(to: CGPoint(x: 343, y: 330))
    g.addLine(to: CGPoint(x: 468, y: 672))
    g.addLine(to: CGPoint(x: 554, y: 330))
    g.addLine(to: CGPoint(x: 643, y: 549))
    g.addLine(to: CGPoint(x: 782, y: 549))
    g.strokePath()
    g.setLineWidth(menu ? 78 : 68)
    g.setStrokeColor(menu || mark ? ink : color(0x56ffda))
    g.move(to: CGPoint(x: 631, y: 698))
    g.addLine(to: CGPoint(x: 805, y: 698))
    g.strokePath()
    let bitmap = NSBitmapImageRep(cgImage: g.makeImage()!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let icons = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
    try render(size, "\(icons)/icon_\(size)x\(size).png")
    try render(size * 2, "\(icons)/icon_\(size)x\(size)@2x.png")
}
try render(1024, "Assets/WisprFast.png")
try render(512, "Sources/MacParakeet/Resources/parakeet-mark.png", mark: true)
try render(18, "Sources/MacParakeet/Resources/menubar-icon.png", menu: true)
try render(36, "Sources/MacParakeet/Resources/menubar-icon@2x.png", menu: true)
