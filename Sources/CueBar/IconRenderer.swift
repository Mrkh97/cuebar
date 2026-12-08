import AppKit

enum IconRenderer {
    static func renderPNG(to path: String) -> Bool {
        let size: CGFloat = 1024
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size),
            pixelsHigh: Int(size),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return false
        }

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return false
        }
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext

        // macOS icon safe canvas inset (824x824 centered inside 1024x1024)
        let inset: CGFloat = 100
        let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
        let cornerRadius: CGFloat = 185

        // Soft drop shadow
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: NSColor(white: 0, alpha: 0.42).cgColor)
        let basePath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)
        NSColor(red: 0.08, green: 0.10, blue: 0.15, alpha: 1.0).setFill()
        basePath.fill()
        cg.restoreGState()

        // Rich dark gradient background clipped to squircle
        cg.saveGState()
        basePath.addClip()
        let bgColors = [
            NSColor(red: 0.12, green: 0.15, blue: 0.23, alpha: 1.0).cgColor,
            NSColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: size / 2, y: cardRect.maxY), end: CGPoint(x: size / 2, y: cardRect.minY), options: [])
        }

        // Subtle radial ambient glow from camera top-center
        let glowColors = [
            NSColor(red: 0.16, green: 0.62, blue: 0.98, alpha: 0.30).cgColor,
            NSColor(red: 0.16, green: 0.62, blue: 0.98, alpha: 0.0).cgColor,
        ] as CFArray
        if let rad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0.0, 1.0]) {
            cg.drawRadialGradient(
                rad,
                startCenter: CGPoint(x: size / 2, y: cardRect.maxY - 90),
                startRadius: 10,
                endCenter: CGPoint(x: size / 2, y: cardRect.maxY - 90),
                endRadius: 430,
                options: []
            )
        }

        // Camera lens indicator pill at top center
        let notchRect = CGRect(x: size / 2 - 76, y: cardRect.maxY - 82, width: 152, height: 34)
        NSColor(white: 1.0, alpha: 0.08).setFill()
        NSBezierPath(roundedRect: notchRect, xRadius: 17, yRadius: 17).fill()

        let lensOuter = CGRect(x: size / 2 - 12, y: notchRect.midY - 12, width: 24, height: 24)
        NSColor(red: 0.15, green: 0.84, blue: 0.54, alpha: 0.95).setFill()
        NSBezierPath(ovalIn: lensOuter).fill()

        // Inner HUD frame
        let hudRect = CGRect(x: cardRect.minX + 76, y: cardRect.minY + 140, width: cardRect.width - 152, height: 500)
        let hudPath = NSBezierPath(roundedRect: hudRect, xRadius: 44, yRadius: 44)
        NSColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 0.88).setFill()
        hudPath.fill()
        NSColor(white: 1.0, alpha: 0.14).setStroke()
        hudPath.lineWidth = 4
        hudPath.stroke()

        // Reading focal band across middle-upper line
        let bandY = hudRect.maxY - 228
        let bandRect = CGRect(x: hudRect.minX + 10, y: bandY, width: hudRect.width - 20, height: 108)
        NSColor(white: 1.0, alpha: 0.06).setFill()
        NSBezierPath(roundedRect: bandRect, xRadius: 18, yRadius: 18).fill()

        // Gold side markers on reading band
        let markerColor = NSColor(red: 0.99, green: 0.83, blue: 0.30, alpha: 0.98)
        markerColor.setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 22, y: bandY + 22, width: 12, height: 64), xRadius: 6, yRadius: 6).fill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.maxX - 34, y: bandY + 22, width: 12, height: 64), xRadius: 6, yRadius: 6).fill()

        // Line 1 (already read — dimmed)
        let line1Y = hudRect.maxY - 94
        NSColor(white: 1.0, alpha: 0.24).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 64, y: line1Y, width: 170, height: 30), xRadius: 15, yRadius: 15).fill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 258, y: line1Y, width: 220, height: 30), xRadius: 15, yRadius: 15).fill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 502, y: line1Y, width: 104, height: 30), xRadius: 15, yRadius: 15).fill()

        // Line 2 (active reading line with glowing blue Word Highlighter pill!)
        let line2Y = bandY + 36
        // Past word on active line
        NSColor(white: 1.0, alpha: 0.34).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 64, y: line2Y, width: 112, height: 36), xRadius: 18, yRadius: 18).fill()

        // Glowing blue highlighted active word pill
        let pillRect = CGRect(x: hudRect.minX + 194, y: line2Y - 16, width: 236, height: 68)
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: 24, color: NSColor(red: 0.14, green: 0.58, blue: 0.98, alpha: 0.85).cgColor)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 20, yRadius: 20)
        NSColor(red: 0.14, green: 0.55, blue: 0.96, alpha: 0.95).setFill()
        pillPath.fill()
        cg.restoreGState()
        NSColor(red: 0.62, green: 0.90, blue: 1.0, alpha: 0.85).setStroke()
        pillPath.lineWidth = 4
        pillPath.stroke()

        // Bright white word bar inside highlight pill
        NSColor.white.setFill()
        NSBezierPath(roundedRect: CGRect(x: pillRect.minX + 24, y: line2Y, width: pillRect.width - 48, height: 36), xRadius: 18, yRadius: 18).fill()

        // Upcoming word on active line
        NSColor(white: 1.0, alpha: 0.86).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 452, y: line2Y, width: 154, height: 36), xRadius: 18, yRadius: 18).fill()

        // Line 3 (upcoming line with gold keyword highlight)
        let line3Y = hudRect.minY + 150
        NSColor(white: 1.0, alpha: 0.72).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 64, y: line3Y, width: 204, height: 30), xRadius: 15, yRadius: 15).fill()
        markerColor.setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 292, y: line3Y, width: 178, height: 30), xRadius: 15, yRadius: 15).fill()
        NSColor(white: 1.0, alpha: 0.72).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 494, y: line3Y, width: 112, height: 30), xRadius: 15, yRadius: 15).fill()

        // Line 4 (fading bottom preview)
        let line4Y = hudRect.minY + 68
        NSColor(white: 1.0, alpha: 0.30).setFill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 64, y: line4Y, width: 256, height: 26), xRadius: 13, yRadius: 13).fill()
        NSBezierPath(roundedRect: CGRect(x: hudRect.minX + 344, y: line4Y, width: 196, height: 26), xRadius: 13, yRadius: 13).fill()

        // Subtle inner rim highlight on outer squircle
        NSColor(white: 1.0, alpha: 0.16).setStroke()
        let borderPath = NSBezierPath(roundedRect: cardRect.insetBy(dx: 2, dy: 2), xRadius: cornerRadius - 2, yRadius: cornerRadius - 2)
        borderPath.lineWidth = 4
        borderPath.stroke()

        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try pngData.write(to: URL(fileURLWithPath: path))
            return true
        } catch {
            fputs("Failed to write icon: \(error)\n", stderr)
            return false
        }
    }
}
