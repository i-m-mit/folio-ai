// Draw the book and waveform at each icon resolution during packaging.
import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(pixels) / 100
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        NSColor(srgbRed: 0.07, green: 0.30, blue: 0.23, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 5, y: 5, width: 90, height: 90), xRadius: 20, yRadius: 20).fill()
        NSColor(srgbRed: 1, green: 0.97, blue: 0.84, alpha: 1).setFill()
        for side: CGFloat in [-1, 1] {
            let page = NSBezierPath()
            page.move(to: NSPoint(x: 50 + side * 2, y: 24))
            page.curve(to: NSPoint(x: 50 + side * 31, y: 31),
                       controlPoint1: NSPoint(x: 50 + side * 12, y: 30),
                       controlPoint2: NSPoint(x: 50 + side * 22, y: 31))
            page.relativeLine(to: NSPoint(x: 0, y: 18))
            page.curve(to: NSPoint(x: 50 + side * 2, y: 42),
                       controlPoint1: NSPoint(x: 50 + side * 22, y: 49),
                       controlPoint2: NSPoint(x: 50 + side * 12, y: 48))
            page.close()
            page.fill()
        }
        for (i, height) in [8, 17, 29, 19, 11].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: CGFloat(31 + i * 8), y: 63 - CGFloat(height)/2,
                                             width: 6, height: CGFloat(height)), xRadius: 3, yRadius: 3).fill()
        }
        NSGraphicsContext.current = nil
        let file = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appending(path: file))
    }
}
