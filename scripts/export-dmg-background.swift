import AppKit

// The SVG names Geist, which macOS only finds once it is registered. sips would draw Helvetica.
let font = URL(filePath: "Keetra/Fonts/Geist-Regular.ttf")
guard CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil) else {
  fatalError("Can't register \(font.path)")
}
guard let image = NSImage(contentsOfFile: "design/dmg/background.svg") else {
  fatalError("Can't read background.svg")
}

for (scale, name) in [(1, "background"), (2, "background@2x")] {
  let (width, height) = (660 * scale, 400 * scale)
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
  try bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(filePath: "design/dmg/\(name).png"))
}
