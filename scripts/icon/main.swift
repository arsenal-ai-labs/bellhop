import AppKit

// Usage:
//   make_icon concepts <outdir>              -> concept-<palette>.png + concepts.png contact sheet
//   make_icon build <palette> <resources>    -> AppIcon.icns, MenuBarIcon(.png|@2x.png), logo.png
let args = CommandLine.arguments

func write(_ rep: NSBitmapImageRep, _ url: URL) {
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

func image(_ rep: NSBitmapImageRep, pt: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: pt, height: pt))
    img.addRepresentation(rep)
    return img
}

func run(_ tool: String, _ arguments: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = arguments
    try! p.run()
    p.waitUntilExit()
    precondition(p.terminationStatus == 0, "\(tool) failed")
}

func palette(_ name: String) -> GlassArt.Palette {
    guard let p = GlassArt.palettes.first(where: { $0.name == name }) else {
        fatalError("unknown palette \(name); options: \(GlassArt.palettes.map(\.name))")
    }
    return p
}

/// Each palette at 512 + small sizes, plus the menu bar glyph in a fake light and dark menu bar.
func contactSheet(_ dir: URL) {
    let pals = GlassArt.palettes
    let w = 600, h = 820
    let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * pals.count, pixelsHigh: h,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
    NSColor(white: 0.94, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w * pals.count, height: h).fill()

    let glyph = image(GlassArt.menuBarGlyph(pixels: 72), pt: 36)
    func tinted(_ c: NSColor) -> NSImage {
        NSImage(size: glyph.size, flipped: false) { r in
            glyph.draw(in: r); c.set(); r.fill(using: .sourceAtop); return true
        }
    }

    for (i, p) in pals.enumerated() {
        let x = CGFloat(i * w)
        image(GlassArt.appIcon(p, pixels: 1024), pt: 512).draw(in: NSRect(x: x + 44, y: 260, width: 512, height: 512))
        var sx = x + 60
        for px in [128, 64, 32, 16] {
            image(GlassArt.appIcon(p, pixels: px * 2), pt: CGFloat(px))
                .draw(in: NSRect(x: sx, y: 150, width: CGFloat(px), height: CGFloat(px)))
            sx += CGFloat(px) + 26
        }
        // Menu bar mock: glyph at real size (18pt) and 2x zoom, light + dark bars.
        for (j, dark) in [false, true].enumerated() {
            let bar = NSRect(x: x + 44 + CGFloat(j) * 262, y: 40, width: 250, height: 80)
            (dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.985, alpha: 1)).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 12, yRadius: 12).fill()
            let g = tinted(dark ? .white : .black)
            g.draw(in: NSRect(x: bar.minX + 40, y: bar.midY - 9, width: 18, height: 18))
            g.draw(in: NSRect(x: bar.minX + 120, y: bar.midY - 18, width: 36, height: 36))
        }
        NSAttributedString(string: p.name, attributes: [.font: NSFont.boldSystemFont(ofSize: 28),
                                                        .foregroundColor: NSColor.darkGray])
            .draw(at: NSPoint(x: x + 44, y: 780))
    }
    NSGraphicsContext.restoreGraphicsState()
    write(sheet, dir.appendingPathComponent("concepts.png"))
}

switch args.dropFirst().first {
case "concepts":
    let dir = URL(fileURLWithPath: args[2], isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for p in GlassArt.palettes { write(GlassArt.appIcon(p, pixels: 1024), dir.appendingPathComponent("concept-\(p.name).png")) }
    write(GlassArt.menuBarGlyph(pixels: 512), dir.appendingPathComponent("menubar-glyph.png"))
    contactSheet(dir)
    print("Concepts written to \(dir.path)")

case "build":
    let p = palette(args[2])
    let res = URL(fileURLWithPath: args[3], isDirectory: true)
    let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try? FileManager.default.removeItem(at: iconset)
    try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for pt in [16, 32, 128, 256, 512] {
        write(GlassArt.appIcon(p, pixels: pt), iconset.appendingPathComponent("icon_\(pt)x\(pt).png"))
        write(GlassArt.appIcon(p, pixels: pt * 2), iconset.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
    }
    run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", res.appendingPathComponent("AppIcon.icns").path])
    write(GlassArt.menuBarGlyph(pixels: 18), res.appendingPathComponent("MenuBarIcon.png"))
    write(GlassArt.menuBarGlyph(pixels: 36), res.appendingPathComponent("MenuBarIcon@2x.png"))
    write(GlassArt.appIcon(p, pixels: 512), res.appendingPathComponent("logo.png"))
    print("Built '\(p.name)' icon into \(res.path)")

default:
    print("usage: make_icon concepts <dir> | build <palette> <resources-dir>")
    exit(2)
}
