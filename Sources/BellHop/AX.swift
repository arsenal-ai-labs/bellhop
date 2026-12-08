import ApplicationServices
import AppKit

/// Thin helpers over the C Accessibility API.
enum AX {
    static func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ el: AXUIElement, _ name: String) -> String? {
        attr(el, name) as? String
    }

    static func children(_ el: AXUIElement) -> [AXUIElement] {
        (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    static func windows(_ el: AXUIElement) -> [AXUIElement] {
        (attr(el, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    }

    static func role(_ el: AXUIElement) -> String { string(el, kAXRoleAttribute) ?? "" }
    static func subrole(_ el: AXUIElement) -> String { string(el, kAXSubroleAttribute) ?? "" }

    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Human-readable dump of an element tree, for diagnosing new macOS layouts.
    static func dump(_ el: AXUIElement, depth: Int = 0, maxDepth: Int = 14, into out: inout String) {
        guard depth <= maxDepth else { return }
        let pad = String(repeating: "  ", count: depth)
        var line = "\(pad)\(role(el))"
        let sub = subrole(el)
        if !sub.isEmpty { line += " [\(sub)]" }
        for name in ["AXIdentifier", "AXTitle", "AXValue", "AXDescription", "AXStackingIdentifier"] {
            if let v = attr(el, name) {
                let s = (v as? String) ?? String(describing: v)
                if !s.isEmpty { line += " \(name)=\(s.debugDescription)" }
            }
        }
        out += line + "\n"
        let kids = depth == 0 ? windows(el) + children(el) : children(el)
        for c in kids { dump(c, depth: depth + 1, maxDepth: maxDepth, into: &out) }
    }
}
