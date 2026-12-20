import AppKit

let output = "Keetra/Assets.xcassets/AppIcon.appiconset"

for size in [16, 32, 64, 128, 256, 512, 1024] {
  let source = "design/icon/app-icon\(size <= 32 ? "-\(size)" : "").svg"
  guard let image = NSImage(contentsOfFile: source) else { fatalError("Can't read \(source)") }
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
  try bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(filePath: "\(output)/icon_\(size).png"))
}
