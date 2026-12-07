import AppKit
// usage: icon <out.png> <topHex> <bottomHex> <glyphHex> <symbol>
let a = CommandLine.arguments
func c(_ h: String) -> NSColor { let v = UInt32(h, radix: 16)!; return NSColor(srgbRed: CGFloat((v>>16)&255)/255, green: CGFloat((v>>8)&255)/255, blue: CGFloat(v&255)/255, alpha: 1) }
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let inset: CGFloat = 100, side = S - inset*2
let rect = NSRect(x: inset, y: inset + 6, width: side, height: side)
let path = NSBezierPath(roundedRect: rect, xRadius: side*0.2237, yRadius: side*0.2237)
let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.28); sh.shadowBlurRadius = 18; sh.shadowOffset = NSSize(width: 0, height: -8)
NSGraphicsContext.saveGraphicsState(); sh.set(); c(a[3]).setFill(); path.fill(); NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: c(a[2]), ending: c(a[3]))!.draw(in: path, angle: -90)
let cfg = NSImage.SymbolConfiguration(pointSize: 430, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [c(a[4])]))
let sym = NSImage(systemSymbolName: a[5], accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
let sz = sym.size
sym.draw(in: NSRect(x: (S-sz.width)/2, y: (S-sz.height)/2 + 6, width: sz.width, height: sz.height))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
