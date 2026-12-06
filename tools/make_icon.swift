import AppKit
// Draws the app icon, the katakana ム on red. Usage: swift tools/make_icon.swift <out.png> <light|dark>
let size: CGFloat = 1024
let dark = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "dark"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let bg: [CGColor] = dark
    ? [NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1).cgColor, NSColor(srgbRed: 0.16, green: 0.05, blue: 0.07, alpha: 1).cgColor]
    : [NSColor(srgbRed: 1.0, green: 0.22, blue: 0.20, alpha: 1).cgColor, NSColor(srgbRed: 0.80, green: 0.02, blue: 0.10, alpha: 1).cgColor]
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bg as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
// Soft glow behind the glyph
let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor(white: 1, alpha: dark ? 0.06 : 0.16).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 560), startRadius: 0, endCenter: CGPoint(x: 512, y: 560), endRadius: 460, options: [])
let para = NSMutableParagraphStyle(); para.alignment = .center
let font = NSFont(name: "HiraginoSans-W8", size: 640) ?? NSFont(name: "Hiragino Sans W8", size: 640) ?? NSFont.boldSystemFont(ofSize: 640)
let glyphColor = dark ? NSColor(srgbRed: 1.0, green: 0.2, blue: 0.22, alpha: 1) : NSColor.white
let shadow = NSShadow(); shadow.shadowColor = NSColor(white: 0, alpha: dark ? 0.5 : 0.25); shadow.shadowBlurRadius = 24; shadow.shadowOffset = NSSize(width: 0, height: -10)
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: glyphColor, .paragraphStyle: para, .shadow: shadow]
let s = NSAttributedString(string: "ム", attributes: attrs)
let b = s.boundingRect(with: NSSize(width: size, height: size), options: [.usesLineFragmentOrigin])
// Nudge right a little: a play triangle sits optically right of center.
s.draw(in: NSRect(x: 26, y: (size - b.height) / 2 + 46, width: size, height: b.height))
let small: [NSAttributedString.Key: Any] = [.font: NSFont(name: "HiraginoSans-W6", size: 96) ?? NSFont.systemFont(ofSize: 96, weight: .semibold), .foregroundColor: NSColor(white: 1, alpha: dark ? 0.7 : 0.9), .paragraphStyle: para]
NSAttributedString(string: "ことのは", attributes: small).draw(in: NSRect(x: 0, y: 96, width: size, height: 130))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
