import AppKit
import CoreImage

/// "Liquid glass" BellHop artwork: a frosted glass service bell wearing a tinted glass bellhop cap,
/// floating over a vivid gradient. Glass shapes really blur and tint what's behind them.
/// Geometry is in a 1024×1024 top-left-origin space.
enum GlassArt {
    struct Palette {
        let name: String
        let bgTop: UInt32, bgBottom: UInt32
        let blobs: [(color: UInt32, x: CGFloat, y: CGFloat, r: CGFloat, a: CGFloat)]
        let capTint: UInt32
        let glassTint: CGFloat   // white overlay strength on the bell
    }

    static let palettes: [Palette] = [
        Palette(name: "midnight", bgTop: 0x1B2350, bgBottom: 0x090C1F,
                blobs: [(0xFF5E62, 560, 300, 300, 0.85), (0x3DD9D6, 300, 760, 360, 0.7), (0x7B5CFF, 820, 820, 320, 0.6)],
                capTint: 0xFF4D5E, glassTint: 0.16),
        Palette(name: "aurora", bgTop: 0x18C6B4, bgBottom: 0x2A3FD6,
                blobs: [(0xFFB36B, 600, 260, 280, 0.9), (0x9BFFE9, 260, 420, 300, 0.55), (0x6A2CFF, 780, 860, 380, 0.7)],
                capTint: 0xFF3D57, glassTint: 0.20),
        Palette(name: "daylight", bgTop: 0xF4F7FF, bgBottom: 0xC9D6F2,
                blobs: [(0xFF7A7A, 560, 300, 300, 0.75), (0x5CC8FF, 280, 760, 360, 0.55), (0xB59CFF, 820, 820, 300, 0.5)],
                capTint: 0xFF3B4E, glassTint: 0.30),
    ]

    // MARK: - Geometry

    static let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    static let cx: CGFloat = 512
    static let baseline: CGFloat = 676

    static func domePath() -> CGPath {
        let w: CGFloat = 470, h: CGFloat = 300
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx - w / 2, y: baseline))
        p.addCurve(to: CGPoint(x: cx, y: baseline - h),
                   control1: CGPoint(x: cx - w / 2, y: baseline - h * 0.72),
                   control2: CGPoint(x: cx - w * 0.29, y: baseline - h))
        p.addCurve(to: CGPoint(x: cx + w / 2, y: baseline),
                   control1: CGPoint(x: cx + w * 0.29, y: baseline - h),
                   control2: CGPoint(x: cx + w / 2, y: baseline - h * 0.72))
        p.closeSubpath()
        return p
    }

    /// The dome's outer curve only (open path), for edge lighting.
    static func domeCurvePath() -> CGPath {
        let w: CGFloat = 470, h: CGFloat = 300
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx - w / 2, y: baseline + 40))
        p.addLine(to: CGPoint(x: cx - w / 2, y: baseline))
        p.addCurve(to: CGPoint(x: cx, y: baseline - h),
                   control1: CGPoint(x: cx - w / 2, y: baseline - h * 0.72),
                   control2: CGPoint(x: cx - w * 0.29, y: baseline - h))
        p.addCurve(to: CGPoint(x: cx + w / 2, y: baseline),
                   control1: CGPoint(x: cx + w * 0.29, y: baseline - h),
                   control2: CGPoint(x: cx + w / 2, y: baseline - h * 0.72))
        p.addLine(to: CGPoint(x: cx + w / 2, y: baseline + 40))
        return p
    }

    static func basePath() -> CGPath {
        CGPath(roundedRect: CGRect(x: cx - 300, y: baseline + 22, width: 600, height: 74),
               cornerWidth: 37, cornerHeight: 37, transform: nil)
    }

    /// Cap = crown + brim, upright, hovering just above the dome.
    static func capPaths() -> (crown: CGPath, brim: CGPath) {
        // Dome top is at baseline - 300; leave a ~30pt gap under the brim.
        var t = CGAffineTransform(translationX: cx, y: baseline - 300 - 30 - 18)
        let crown = CGPath(roundedRect: CGRect(x: -92, y: -118, width: 184, height: 108),
                           cornerWidth: 30, cornerHeight: 30, transform: &t)
        let brim = CGPath(roundedRect: CGRect(x: -122, y: -22, width: 244, height: 40),
                          cornerWidth: 20, cornerHeight: 20, transform: &t)
        return (crown, brim)
    }

    // MARK: - App icon

    static func appIcon(_ pal: Palette, pixels: Int) -> NSBitmapImageRep {
        let s = CGFloat(pixels) / 1024
        // 1) Background alone, so glass can sample a blurred copy of it.
        let bgRep = canvas(pixels) { ctx in drawBackground(ctx, pal) }
        let bgImage = bgRep.cgImage!
        let blurred = blur(bgImage, radius: 34 * s, pixels: pixels)
        let clear = blur(bgImage, radius: 5 * s, pixels: pixels)

        return canvas(pixels) { ctx in
            drawBackground(ctx, pal)

            ctx.saveGState()
            ctx.addPath(squircle(body)); ctx.clip()

            // Contact shadow under the bell.
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 50, color: NSColor(white: 0, alpha: 0.45).cgColor)
            ctx.setFillColor(NSColor(white: 0, alpha: 0.25).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - 280, y: baseline + 92, width: 560, height: 34))
            ctx.restoreGState()

            let white = NSColor.white
            glass(ctx, basePath(), blurred: blurred, tint: white, tintAlpha: pal.glassTint + 0.06, rim: 5)
            clearGlass(ctx, domePath(), backdrop: clear)
            let cap = capPaths()
            let red = rgb(pal.capTint)
            glass(ctx, cap.brim, blurred: blurred, tint: red, tintAlpha: 0.5, rim: 4)
            glass(ctx, cap.crown, blurred: blurred, tint: red, tintAlpha: 0.36, rim: 5, specular: true)
            ctx.restoreGState()

            // Thin bright edge around the whole icon body (glass slab).
            ctx.saveGState()
            ctx.addPath(squircle(body.insetBy(dx: 2, dy: 2)))
            ctx.setLineWidth(3)
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.22).cgColor)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Clear, glossy glass: barely blurred, slightly magnified backdrop (lens), fresnel edge,
    /// a crisp crescent highlight and a small glint.
    private static func clearGlass(_ ctx: CGContext, _ path: CGPath, backdrop: CGImage) {
        let box = path.boundingBoxOfPath

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 20), blur: 44, color: NSColor(white: 0, alpha: 0.32).cgColor)
        ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        // Lens: backdrop magnified ~7% around the dome centre.
        ctx.saveGState()
        let c = CGPoint(x: box.midX, y: box.midY)
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: 1.07, y: 1.07); ctx.translateBy(x: -c.x, y: -c.y)
        ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(backdrop, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        ctx.restoreGState()
        // Very light body tint so it still reads as an object.
        linear(ctx, [NSColor(white: 1, alpha: 0.16), NSColor(white: 1, alpha: 0.03)],
               from: CGPoint(x: box.midX, y: box.minY), to: CGPoint(x: box.midX, y: box.maxY))
        // Fresnel: a soft glow that builds toward the curved edge (stacked strokes = smooth falloff).
        // Only the curve, not the flat bottom, so there's no hard inner outline.
        ctx.saveGState()
        ctx.setLineCap(.round)
        for w in stride(from: CGFloat(110), through: 14, by: -12) {
            ctx.addPath(domeCurvePath())
            ctx.setLineWidth(w)
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.035).cgColor)
            ctx.strokePath()
        }
        ctx.restoreGState()
        // Bottom caustic: light focused near the base.
        radial(ctx, [NSColor(white: 1, alpha: 0.35), NSColor(white: 1, alpha: 0)],
               center: CGPoint(x: box.midX + box.width * 0.12, y: box.maxY + 6), radius: box.width * 0.42)

        // Crescent highlight hugging the upper-left curve.
        let crescent = CGMutablePath()
        let hx = box.minX, hy = box.maxY, w = box.width, h = box.height
        crescent.move(to: CGPoint(x: hx + w * 0.10, y: hy - h * 0.28))
        crescent.addCurve(to: CGPoint(x: hx + w * 0.47, y: hy - h * 0.93),
                          control1: CGPoint(x: hx + w * 0.10, y: hy - h * 0.70),
                          control2: CGPoint(x: hx + w * 0.27, y: hy - h * 0.92))
        crescent.addCurve(to: CGPoint(x: hx + w * 0.17, y: hy - h * 0.34),
                          control1: CGPoint(x: hx + w * 0.30, y: hy - h * 0.86),
                          control2: CGPoint(x: hx + w * 0.17, y: hy - h * 0.66))
        crescent.closeSubpath()
        ctx.saveGState()
        ctx.addPath(crescent); ctx.clip()
        linear(ctx, [NSColor(white: 1, alpha: 0.95), NSColor(white: 1, alpha: 0.15)],
               from: CGPoint(x: hx + w * 0.4, y: hy - h * 0.95), to: CGPoint(x: hx + w * 0.12, y: hy - h * 0.3))
        ctx.restoreGState()
        // Small glint upper right.
        ctx.saveGState()
        ctx.translateBy(x: hx + w * 0.70, y: hy - h * 0.80)
        ctx.rotate(by: 0.55)
        radial(ctx, [NSColor(white: 1, alpha: 0.9), NSColor(white: 1, alpha: 0)], center: .zero, radius: 30)
        ctx.restoreGState()
        ctx.restoreGState()

        // Crisp rim.
        ctx.saveGState()
        let stroke = path.copy(strokingWithWidth: 12, lineCap: .round, lineJoin: .round, miterLimit: 10)
        ctx.addPath(path); ctx.clip()
        ctx.addPath(stroke); ctx.clip()
        linear(ctx, [NSColor(white: 1, alpha: 1), NSColor(white: 1, alpha: 0.35), NSColor(white: 1, alpha: 0.75)],
               from: CGPoint(x: box.midX, y: box.minY), to: CGPoint(x: box.midX, y: box.maxY))
        ctx.restoreGState()
    }

    /// Draws one frosted-glass shape: shadow, blurred backdrop, tint, inner light, rim.
    private static func glass(_ ctx: CGContext, _ path: CGPath, blurred: CGImage, tint: NSColor,
                              tintAlpha: CGFloat, rim: CGFloat, specular: Bool = false) {
        let box = path.boundingBoxOfPath

        // Soft drop shadow (interior gets covered by the backdrop below).
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: NSColor(white: 0, alpha: 0.35).cgColor)
        ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        // Frosted backdrop: blurred background, slightly brightened.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(blurred, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        ctx.restoreGState()
        // Tint: stronger at the top, lighter at the bottom.
        linear(ctx, [tint.withAlphaComponent(tintAlpha + 0.14), tint.withAlphaComponent(max(0, tintAlpha - 0.06))],
               from: CGPoint(x: box.midX, y: box.minY), to: CGPoint(x: box.midX, y: box.maxY))
        // Inner light pooling at the bottom edge (refraction).
        radial(ctx, [NSColor(white: 1, alpha: 0.28), NSColor(white: 1, alpha: 0)],
               center: CGPoint(x: box.midX, y: box.maxY + box.height * 0.15), radius: box.width * 0.55)
        if specular {
            // Broad soft highlight top-left.
            radial(ctx, [NSColor(white: 1, alpha: 0.55), NSColor(white: 1, alpha: 0)],
                   center: CGPoint(x: box.minX + box.width * 0.32, y: box.minY + box.height * 0.22),
                   radius: box.width * 0.33)
        }
        ctx.restoreGState()

        // Rim: bright on top, fading toward the bottom.
        ctx.saveGState()
        let stroke = path.copy(strokingWithWidth: rim * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
        ctx.addPath(path); ctx.clip()           // inner half of the stroke only
        ctx.addPath(stroke); ctx.clip()
        linear(ctx, [NSColor(white: 1, alpha: 0.95), NSColor(white: 1, alpha: 0.25), NSColor(white: 1, alpha: 0.6)],
               from: CGPoint(x: box.midX, y: box.minY), to: CGPoint(x: box.midX, y: box.maxY))
        ctx.restoreGState()
    }

    private static func drawBackground(_ ctx: CGContext, _ pal: Palette) {
        let shape = squircle(body)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 30, color: NSColor(white: 0, alpha: 0.3).cgColor)
        ctx.addPath(shape); ctx.setFillColor(rgb(pal.bgBottom).cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        linear(ctx, [rgb(pal.bgTop), rgb(pal.bgBottom)], from: CGPoint(x: 300, y: 100), to: CGPoint(x: 724, y: 924))
        for b in pal.blobs {
            radial(ctx, [rgb(b.color).withAlphaComponent(b.a), rgb(b.color).withAlphaComponent(0)],
                   center: CGPoint(x: b.x, y: b.y), radius: b.r)
        }
        ctx.restoreGState()
    }

    // MARK: - Menu bar glyph (template: black + alpha)

    /// Bold, simple silhouette: dome + base + tilted cap, separated by clean gaps so it reads at 16–22pt.
    static func menuBarGlyph(pixels: Int) -> NSBitmapImageRep {
        canvas(pixels) { ctx in
            // Fit the bell art (roughly x 212…812, y 230…770) into the square with ~4% padding.
            ctx.translateBy(x: 512, y: 512)
            ctx.scaleBy(x: 1.6, y: 1.6)
            ctx.translateBy(x: -512, y: -490)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(domePath()); ctx.fillPath()
            ctx.addPath(basePath()); ctx.fillPath()
            let cap = capPaths()
            // Gap: knock out a halo around the cap so it separates from the dome.
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.addPath(cap.crown.copy(strokingWithWidth: 44, lineCap: .round, lineJoin: .round, miterLimit: 10))
            ctx.addPath(cap.brim.copy(strokingWithWidth: 44, lineCap: .round, lineJoin: .round, miterLimit: 10))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(cap.crown); ctx.fillPath()
            ctx.addPath(cap.brim); ctx.fillPath()
        }
    }

    // MARK: - Plumbing

    static func canvas(_ pixels: Int, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        let g = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = g
        let ctx = g.cgContext
        ctx.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let s = CGFloat(pixels) / 1024
        ctx.translateBy(x: 0, y: CGFloat(pixels))
        ctx.scaleBy(x: s, y: -s)
        ctx.interpolationQuality = .high
        draw(ctx)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static let ci = CIContext(options: nil)

    private static func blur(_ image: CGImage, radius: CGFloat, pixels: Int) -> CGImage {
        let input = CIImage(cgImage: image).clampedToExtent()
        let f = CIFilter(name: "CIGaussianBlur")!
        f.setValue(input, forKey: kCIInputImageKey)
        f.setValue(max(0.5, radius), forKey: kCIInputRadiusKey)
        let out = f.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return ci.createCGImage(out, from: out.extent)!
    }

    static func squircle(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let c = r.width * 0.185 * 1.2
        let minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        p.move(to: CGPoint(x: minX + c, y: minY))
        p.addLine(to: CGPoint(x: maxX - c, y: minY))
        p.addCurve(to: CGPoint(x: maxX, y: minY + c), control1: CGPoint(x: maxX - c * 0.35, y: minY), control2: CGPoint(x: maxX, y: minY + c * 0.35))
        p.addLine(to: CGPoint(x: maxX, y: maxY - c))
        p.addCurve(to: CGPoint(x: maxX - c, y: maxY), control1: CGPoint(x: maxX, y: maxY - c * 0.35), control2: CGPoint(x: maxX - c * 0.35, y: maxY))
        p.addLine(to: CGPoint(x: minX + c, y: maxY))
        p.addCurve(to: CGPoint(x: minX, y: maxY - c), control1: CGPoint(x: minX + c * 0.35, y: maxY), control2: CGPoint(x: minX, y: maxY - c * 0.35))
        p.addLine(to: CGPoint(x: minX, y: minY + c))
        p.addCurve(to: CGPoint(x: minX + c, y: minY), control1: CGPoint(x: minX, y: minY + c * 0.35), control2: CGPoint(x: minX + c * 0.35, y: minY))
        p.closeSubpath()
        return p
    }

    private static func linear(_ ctx: CGContext, _ colors: [NSColor], from: CGPoint, to: CGPoint) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: nil)!
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func radial(_ ctx: CGContext, _ colors: [NSColor], center: CGPoint, radius: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: nil)!
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
