import AppKit
import SwiftUI

/// The drive icon: the Mac's own network-drive icon, loaded from the system at run time,
/// turned gray, with its globe smoothed away and the Hugging Face logo in its place.
/// Nothing is redrawn by hand, so the shape is exactly the system's.
@MainActor
enum DriveArtwork {
    private static var cache: [Int: NSImage] = [:]

    static func image(pixels: Int) -> NSImage {
        if let cached = cache[pixels] { return cached }
        let image = render(pixels: pixels)
        cache[pixels] = image
        return image
    }

    private static func render(pixels n: Int) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32)!
        let system = NSWorkspace.shared.icon(forFileType: "'srvr'")       // the network-drive icon
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        system.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        context.flushGraphics()

        let data = rep.bitmapData!
        func offset(_ x: Int, _ y: Int) -> Int { (y * n + x) * 4 }
        // 1. Gray, and lighter: keep the system's shading, drop its color.
        for index in stride(from: 0, to: n * n * 4, by: 4) {
            let alpha = Double(data[index + 3]) / 255
            guard alpha > 0 else { continue }
            let red = Double(data[index]) / 255 / alpha, green = Double(data[index + 1]) / 255 / alpha
            let blue = Double(data[index + 2]) / 255 / alpha
            let gray = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            let light = min(1, 1 - (1 - gray) * 0.62)
            let value = UInt8((light * alpha * 255).rounded())
            data[index] = value; data[index + 1] = value; data[index + 2] = value
        }
        // 2. Remove the globe: across the middle of the face, each row becomes a blend
        //    of the plain face just left and just right of where the globe was.
        let left = Int(Double(n) * 0.27), right = Int(Double(n) * 0.73)
        for y in Int(Double(n) * 0.24)...Int(Double(n) * 0.72) {
            let a = Double(data[offset(left, y)]), b = Double(data[offset(right, y)])
            for x in (left + 1)..<right {
                let t = Double(x - left) / Double(right - left)
                let value = UInt8((a + (b - a) * t).rounded())
                let index = offset(x, y)
                data[index] = value; data[index + 1] = value; data[index + 2] = value; data[index + 3] = 255
            }
        }
        // 3. The Hugging Face logo, flat on the face.
        if let logo = NSImage(data: Data(Logo.svg.utf8)) {
            let width = Double(n) * 0.46, height = width * logo.size.height / logo.size.width
            logo.draw(in: NSRect(x: (Double(n) - width) / 2, y: Double(n) * 0.54 - height / 2,
                                 width: width, height: height))
        }
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: n, height: n))
        image.addRepresentation(rep)
        return image
    }
}

struct DriveIcon: View {
    var size: CGFloat
    var body: some View {
        Image(nsImage: DriveArtwork.image(pixels: size > 128 ? 1024 : 256))
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
