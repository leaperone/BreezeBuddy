import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift generate-icon.swift OUTPUT.png\n", stderr)
    exit(2)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)

image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else {
    fputs("Unable to create graphics context\n", stderr)
    exit(1)
}

let canvas = NSRect(origin: .zero, size: size)
context.clear(canvas)

let backgroundPath = NSBezierPath(
    roundedRect: NSRect(x: 52, y: 52, width: 920, height: 920),
    xRadius: 218,
    yRadius: 218
)
let gradient = NSGradient(colors: [
    NSColor(calibratedWhite: 0.86, alpha: 1),
    NSColor(calibratedWhite: 0.58, alpha: 1)
])!
gradient.draw(in: backgroundPath, angle: -54)

context.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
shadow.shadowBlurRadius = 44
shadow.shadowOffset = NSSize(width: 0, height: -18)
shadow.set()

let cage = NSBezierPath(ovalIn: NSRect(x: 194, y: 274, width: 636, height: 636))
NSColor.white.withAlphaComponent(0.96).setFill()
cage.fill()
context.restoreGState()

let inner = NSBezierPath(ovalIn: NSRect(x: 230, y: 310, width: 564, height: 564))
NSColor(calibratedWhite: 0.67, alpha: 1).setFill()
inner.fill()

context.saveGState()
context.translateBy(x: 512, y: 592)
for index in 0 ..< 4 {
    context.saveGState()
    context.rotate(by: CGFloat(index) * 2 * .pi / 4)
    let blade = NSBezierPath()
    blade.move(to: NSPoint(x: 34, y: -12))
    blade.curve(
        to: NSPoint(x: 246, y: 54),
        controlPoint1: NSPoint(x: 98, y: -48),
        controlPoint2: NSPoint(x: 198, y: -22)
    )
    blade.curve(
        to: NSPoint(x: 158, y: 190),
        controlPoint1: NSPoint(x: 270, y: 104),
        controlPoint2: NSPoint(x: 224, y: 173)
    )
    blade.curve(
        to: NSPoint(x: 44, y: 54),
        controlPoint1: NSPoint(x: 102, y: 164),
        controlPoint2: NSPoint(x: 50, y: 96)
    )
    blade.close()
    NSColor(calibratedWhite: 0.94, alpha: 0.96).setFill()
    blade.fill()
    context.restoreGState()
}
context.restoreGState()

let hub = NSBezierPath(ovalIn: NSRect(x: 426, y: 506, width: 172, height: 172))
NSColor(calibratedWhite: 0.78, alpha: 1).setFill()
hub.fill()

let stem = NSBezierPath(
    roundedRect: NSRect(x: 475, y: 188, width: 74, height: 250),
    xRadius: 37,
    yRadius: 37
)
stem.lineWidth = 12
NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
stem.fill()

let base = NSBezierPath(
    roundedRect: NSRect(x: 326, y: 140, width: 372, height: 104),
    xRadius: 52,
    yRadius: 52
)
NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
base.fill()

let led = NSBezierPath(ovalIn: NSRect(x: 497, y: 178, width: 30, height: 30))
NSColor(calibratedWhite: 0.46, alpha: 1).setFill()
led.fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Unable to encode icon\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: outputURL, options: .atomic)
