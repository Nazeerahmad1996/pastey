import AppKit
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
let backdrop = NSBezierPath(roundedRect: NSRect(x: 62, y: 62, width: 900, height: 900), xRadius: 210, yRadius: 210)
NSGradient(starting: NSColor(calibratedRed: 1, green: 0.68, blue: 0.2, alpha: 1), ending: NSColor(calibratedRed: 0.94, green: 0.32, blue: 0.12, alpha: 1))!.draw(in: backdrop, angle: -75)
let paper = NSBezierPath(roundedRect: NSRect(x: 292, y: 225, width: 440, height: 545), xRadius: 58, yRadius: 58)
NSColor.white.setFill(); paper.fill()
let clip = NSBezierPath(roundedRect: NSRect(x: 397, y: 715, width: 230, height: 102), xRadius: 32, yRadius: 32)
NSColor(calibratedRed: 0.7, green: 0.25, blue: 0.1, alpha: 1).setFill(); clip.fill()
for (x, y, width) in [(370.0, 590.0, 285.0), (370, 500, 285), (370, 410, 185)] {
 let line = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: 30), xRadius: 15, yRadius: 15)
 NSColor(calibratedRed: 0.97, green: 0.49, blue: 0.2, alpha: 1).setFill(); line.fill()
}
image.unlockFocus()
for size in [16, 32, 128, 256, 512] {
 for scale in [1, 2] {
  let pixels = size * scale
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
  NSGraphicsContext.restoreGraphicsState()
  let suffix = scale == 2 ? "@2x" : ""
  try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
 }
}
