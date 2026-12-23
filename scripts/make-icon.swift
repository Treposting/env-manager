// Draws the app icon: KEY=value as an equals sign. The upper bar is the key; the lower one is
// a hidden value, three dots.
//
//   swift scripts/make-icon.swift build/AppIcon.iconset build/AppIcon.icon
//
// The .iconset becomes AppIcon.icns (macOS 13–15). The Icon Composer file is for macOS 26+,
// where the bar and the dots are separate layers of Liquid Glass. site/assets/logo.svg has the
// same geometry.
import AppKit

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
let icon = URL(fileURLWithPath: CommandLine.arguments[2])

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// Coordinates are for a 512-point canvas with y pointing up.
func drawBar() {
    color(0xE9F7F1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 124, y: 276, width: 264, height: 72), xRadius: 36, yRadius: 36).fill()
}

func drawDots() {
    color(0xFFB03A).setFill()
    for x in [124, 220, 316] as [CGFloat] {
        NSBezierPath(ovalIn: NSRect(x: x, y: 164, width: 72, height: 72)).fill()
    }
}

/// The rounded tile older systems expect in the image itself.
func drawTile() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 412, height: 412), xRadius: 92, yRadius: 92)
    NSGradient(starting: color(0x0C3F3A), ending: color(0x177064))!.draw(in: tile, angle: 90)
}

func render(_ pixels: Int, scale: CGFloat = 1, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2)
    context.scaleBy(x: CGFloat(pixels) / 512 * scale, y: CGFloat(pixels) / 512 * scale)
    context.translateBy(x: -256, y: -256)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try render(size * scale) { drawTile(); drawBar(); drawDots() }.write(to: iconset.appendingPathComponent(name))
    }
}

// Icon Composer draws the background and macOS masks it, so the marks fill the canvas instead
// of a 412-point tile.
let assets = icon.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try render(1024, scale: 512 / 412, drawBar).write(to: assets.appendingPathComponent("bar.png"))
try render(1024, scale: 512 / 412, drawDots).write(to: assets.appendingPathComponent("dots.png"))
let json = """
{
  "fill-specializations" : [
    { "value" : { "automatic-gradient" : "srgb:0.07843,0.40784,0.36471,1.00000" } },
    { "appearance" : "dark", "value" : { "automatic-gradient" : "srgb:0.03922,0.16471,0.15294,1.00000" } }
  ],
  "groups" : [
    {
      "layers" : [
        { "glass" : true, "image-name" : "dots.png", "name" : "Hidden value" },
        { "glass" : true, "image-name" : "bar.png", "name" : "Key" }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.4 },
      "specular" : true,
      "translucency" : { "enabled" : true, "value" : 0.25 }
    }
  ],
  "supported-platforms" : { "squares" : "shared" }
}
"""
try Data(json.utf8).write(to: icon.appendingPathComponent("icon.json"))
