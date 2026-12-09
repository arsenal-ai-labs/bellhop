import AppKit
import SwiftUI

/// BellHop's menu bar glyph (Resources/MenuBarIcon.png, template) in its three states.
enum MenuBarIcon {
    enum State { case active, needsPermission, disabled }

    private static let base: NSImage? = {
        guard let img = Bundle.main.image(forResource: "MenuBarIcon") else { return nil }
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = true
        return img
    }()

    private static var cache: [State: NSImage] = [:]

    static func image(_ state: State) -> NSImage? {
        if let c = cache[state] { return c }
        guard let base else { return nil }
        let size = base.size
        let img = NSImage(size: size, flipped: false) { rect in
            switch state {
            case .active:
                base.draw(in: rect)
            case .disabled:
                base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.35)
            case .needsPermission:
                base.draw(in: rect)
                // Punch a ring and draw a dot top-right, like SF Symbols' badge variants.
                let dot = NSRect(x: rect.maxX - 7, y: rect.maxY - 7, width: 7, height: 7)
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor.black.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        img.isTemplate = true
        cache[state] = img
        return img
    }

    /// SwiftUI view for the MenuBarExtra label; falls back to SF Symbols if the asset is missing.
    @ViewBuilder
    static func label(_ state: State) -> some View {
        if let img = image(state) {
            Image(nsImage: img)
        } else {
            switch state {
            case .active: Image(systemName: "bell.fill")
            case .needsPermission: Image(systemName: "bell.badge")
            case .disabled: Image(systemName: "bell.slash")
            }
        }
    }
}
