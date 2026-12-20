import AppKit

// Slots with equal pixel sizes can need separate files: macOS fits their tiles to different sizes.
let exports = [
  ("app-icon-16", 16, "icon_16"),
  ("app-icon-16", 32, "icon_16@2x"),
  ("app-icon-32", 32, "icon_32"),
  ("app-icon-128", 64, "icon_64"),
  ("app-icon-128", 128, "icon_128"),
  ("app-icon-128", 256, "icon_128@2x"),
  ("app-icon", 256, "icon_256"),
  ("app-icon", 512, "icon_512"),
  ("app-icon", 1024, "icon_1024"),
]

for (source, size, name) in exports {
  guard let image = NSImage(contentsOfFile: "design/icon/\(source).svg") else {
    fatalError("Can't read \(source).svg")
  }
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
  try bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(filePath: "Keetra/Assets.xcassets/AppIcon.appiconset/\(name).png"))
}
