// Run from the project root with swift icon/make-icon.swift.
import AppKit

func draw(_ pixels: Int) -> Data {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    c.translateBy(x: 0, y: CGFloat(pixels))
    c.scaleBy(x: scale, y: -scale)

    // Clip the whole design once so the curved edges stay transparent.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    c.addPath(CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil))
    c.clip()
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    c.setFillColor(red: 7/255, green: 89/255, blue: 83/255, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    // The menu bar wraps around the display notch.
    c.setFillColor(red: 53/255, green: 226/255, blue: 173/255, alpha: 1)
    c.move(to: CGPoint(x: 0, y: 0))
    c.addLine(to: CGPoint(x: 396, y: 0))
    c.addLine(to: CGPoint(x: 396, y: 100))
    c.addQuadCurve(to: CGPoint(x: 416, y: 120), control: CGPoint(x: 416, y: 100))
    c.addLine(to: CGPoint(x: 416, y: 154))
    c.addQuadCurve(to: CGPoint(x: 450, y: 188), control: CGPoint(x: 416, y: 188))
    c.addLine(to: CGPoint(x: 574, y: 188))
    c.addQuadCurve(to: CGPoint(x: 608, y: 154), control: CGPoint(x: 608, y: 188))
    c.addLine(to: CGPoint(x: 608, y: 120))
    c.addQuadCurve(to: CGPoint(x: 628, y: 100), control: CGPoint(x: 608, y: 100))
    c.addLine(to: CGPoint(x: 628, y: 0))
    c.addLine(to: CGPoint(x: 1024, y: 0))
    c.addLine(to: CGPoint(x: 1024, y: 320))
    c.addLine(to: CGPoint(x: 0, y: 320))
    c.fillPath()
    c.endTransparencyLayer()

    // The pointer tip crosses into the bar.
    c.setFillColor(CGColor.white)
    c.setStrokeColor(CGColor.white)
    c.setLineJoin(.round)
    c.setLineWidth(32)
    c.move(to: CGPoint(x: 362, y: 251))
    for (x, y) in [(362, 705), (473, 597), (547, 761), (638, 720), (564, 556), (721, 547)] {
        c.addLine(to: CGPoint(x: x, y: y))
    }
    c.closePath()
    c.drawPath(using: .fillStroke)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let files = FileManager.default
let iconset = files.temporaryDirectory.appendingPathComponent("\(UUID()).iconset")
try files.createDirectory(at: iconset, withIntermediateDirectories: false)
defer { try? files.removeItem(at: iconset) }

// macOS adds a grey frame to 16 and 32 px entries. Let it scale down the larger sizes.
for size in [128, 256, 512] {
    let name = "icon_\(size)x\(size)"
    let png = draw(size)
    try png.write(to: iconset.appendingPathComponent("\(name).png"))
    try draw(size * 2).write(to: iconset.appendingPathComponent("\(name)@2x.png"))
    if size == 512 { try png.write(to: URL(fileURLWithPath: "icon/icon.png")) }
}

let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", "AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
if tool.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
