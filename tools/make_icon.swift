// Draws the app icon to match the header badge in ContentView:
// blue -> violet gradient with the white "signature" symbol.
// Runs on macOS during the build: swift tools/make_icon.swift <out.png>
import AppKit

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)! // no alpha

let colors = [CGColor(colorSpace: space, components: [0.25, 0.55, 1.0, 1])!,
              CGColor(colorSpace: space, components: [0.55, 0.33, 1.0, 1])!] as CFArray
let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size / 2), end: CGPoint(x: size, y: size / 2), options: [])

// Same proportion as the header: a 24pt bold symbol in a 54pt badge
let config = NSImage.SymbolConfiguration(pointSize: CGFloat(size) * 24 / 54, weight: .bold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
guard let symbol = NSImage(systemSymbolName: "signature", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) else { fatalError("signature symbol unavailable") }

NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
var s = symbol.size
let fit = min(1, CGFloat(size) * 0.82 / max(s.width, s.height))
s = NSSize(width: s.width * fit, height: s.height * fit)
symbol.draw(in: NSRect(x: (CGFloat(size) - s.width) / 2, y: (CGFloat(size) - s.height) / 2,
                       width: s.width, height: s.height))

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
