// Draws the app icon: a list of keys and values, with one value still missing.
//
//   swift scripts/make-icon.swift build/AppIcon.iconset build/AppIcon.icon
//
// The .iconset becomes AppIcon.icns (macOS 13–15); the Icon Composer file is for macOS 26+.
import AppKit

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
let icon = URL(fileURLWithPath: CommandLine.arguments[2])

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// `marksOnly` leaves out the tile and scales the marks up: Icon Composer draws its own
/// background and macOS 26 masks it.
func render(_ pixels: Int, marksOnly: Bool = false) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(pixels) / 512
    context.scaleBy(x: scale, y: scale)
    if marksOnly {
        context.translateBy(x: 256, y: 256)
        context.scaleBy(x: 512 / 412, y: 512 / 412)
        context.translateBy(x: -256, y: -256)
    } else {
        color(0x0F3D3E).setFill()
        NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 412, height: 412), xRadius: 92, yRadius: 92).fill()
    }

    func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: 46), xRadius: 23, yRadius: 23)
    }
    for y in [327, 233, 139] as [CGFloat] {
        color(0x7FD1B9).setFill()
        pill(118, y, 84).fill()
        if y == 139 {
            color(0xFFB84D).setStroke()
            let missing = NSBezierPath(roundedRect: NSRect(x: 235, y: y + 7, width: 152, height: 32), xRadius: 16, yRadius: 16)
            missing.lineWidth = 14
            missing.stroke()
        } else {
            color(0xF4F1E8).setFill()
            pill(228, y, 166).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let assets = icon.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try render(1024, marksOnly: true).write(to: assets.appendingPathComponent("marks.png"))
let json = """
{
  "fill" : { "solid" : "srgb:0.05882,0.23922,0.24314,1.00000" },
  "groups" : [
    {
      "layers" : [ { "glass" : false, "image-name" : "marks.png", "name" : "Marks" } ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.3 },
      "specular" : true
    }
  ],
  "supported-platforms" : { "squares" : "shared" }
}
"""
try Data(json.utf8).write(to: icon.appendingPathComponent("icon.json"))
