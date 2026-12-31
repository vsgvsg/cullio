// Draws the app icon. Usage: swift make-icon.swift <output.iconset>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: Double(pixels) / 1024, y: Double(pixels) / 1024)
    NSColor(red: 0.10, green: 0.23, blue: 0.24, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
    func card(_ angle: Double, _ color: NSColor) {
        context.saveGState()
        context.translateBy(x: 512, y: 380)
        context.rotate(by: angle * .pi / 180)
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: -190, y: -110, width: 380, height: 460), xRadius: 36, yRadius: 36).fill()
        context.restoreGState()
    }
    card(20, NSColor(white: 1, alpha: 0.25))
    card(9, NSColor(white: 1, alpha: 0.45))
    card(-4, NSColor(red: 0.98, green: 0.95, blue: 0.88, alpha: 1))
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 420, y: 500))
    check.line(to: NSPoint(x: 500, y: 415))
    check.line(to: NSPoint(x: 640, y: 600))
    check.lineWidth = 58
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor(red: 0.13, green: 0.60, blue: 0.42, alpha: 1).setStroke()
    check.stroke()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
