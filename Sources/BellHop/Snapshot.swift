import AppKit
import BellHopCore
import SwiftUI

/// `BellHop --snapshot <dir>` renders each settings tab and the menu to PNGs, then exits.
/// Used for documentation and for checking the UI without screen-recording permission.
@MainActor
enum Snapshot {
    /// `--snapshot-query <q>`: pre-run an online search in the Sounds tab snapshot.
    static var searchQuery: String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--snapshot-query"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let model = AppModel.shared
        model.injectSampleLog()

        Task { @MainActor in
            if let q = searchQuery {
                let s = OnlineSoundSearch()
                s.query = q
                await s.search()
                if let first = s.results.first { await s.preview(first, player: model.player) }
                OnlineSoundSearch.snapshotInstance = s
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            do {
                for (tab, name) in [(SettingsTab.rules, "rules"), (.sounds, "sounds"), (.activity, "activity"), (.general, "general")] {
                    model.selectedTab = tab
                    if tab == .rules {
                        // Show the regex sender UI on a throwaway rule (not saved: snapshot exits before any write matters).
                        var demo = Rule(name: "Team leads", app: "Slack", sender: "^(Jane Doe|John Smith)$", senderIsRegex: true,
                                        soundID: "builtin:Marimba")
                        demo.id = UUID()
                        model.snapshotRules([demo] + model.rules)
                        model.selectedRuleID = demo.id
                    }
                    let view = SettingsView().environmentObject(model).environmentObject(model.library)
                        .frame(width: 900, height: 600)
                    render(view, size: NSSize(width: 900, height: 600), to: dir.appendingPathComponent("\(name).png"))
                }
                let menu = MenuContent().environmentObject(model).environmentObject(model.library)
                    .background(Color(nsColor: .windowBackgroundColor))
                render(menu, size: NSSize(width: 320, height: 420), to: dir.appendingPathComponent("menu.png"), fit: true)
                // Menu bar states on light/dark strips at 2x, and the bundle icon as Finder sees it.
                let states: [(MenuBarIcon.State, String)] = [(.active, "active"), (.needsPermission, "needs-permission"), (.disabled, "disabled")]
                let strip = NSImage(size: NSSize(width: 3 * 44 + 20, height: 2 * 36 + 10), flipped: false) { r in
                    for (row, dark) in [false, true].enumerated() {
                        (dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.97, alpha: 1)).setFill()
                        NSRect(x: 0, y: CGFloat(row) * 41, width: r.width, height: 36).fill()
                        for (i, st) in states.enumerated() {
                            guard let g = MenuBarIcon.image(st.0) else { continue }
                            let tinted = NSImage(size: g.size, flipped: false) { gr in
                                g.draw(in: gr); (dark ? NSColor.white : NSColor.black).set(); gr.fill(using: .sourceAtop); return true
                            }
                            tinted.draw(in: NSRect(x: 16 + CGFloat(i) * 46, y: CGFloat(row) * 41 + 9, width: 18, height: 18))
                        }
                    }
                    return true
                }
                if let tiff = strip.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("menubar-states.png"))
                }
                let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
                icon.size = NSSize(width: 256, height: 256)
                if let tiff = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("bundle-icon.png"))
                }
                print("Snapshots written to \(dir.path)")
                exit(0)
            }
        }
        return true
    }

    private static func render<V: View>(_ view: V, size: NSSize, to url: URL, fit: Bool = false) {
        let host = NSHostingView(rootView: view)
        var frame = NSRect(origin: .zero, size: size)
        if fit {
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            frame.size = host.fittingSize
        }
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.displayIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}

extension AppModel {
    /// Fake activity for snapshots.
    func injectSampleLog() {
        let samples = [
            CapturedNotification(appName: "Slack", title: "#prod-alerts", body: "Deploy failed on api-7"),
            CapturedNotification(appName: "Messages", title: "Jane", body: "Running 5 min late"),
            CapturedNotification(appName: "Calendar", title: "Standup", body: "in 5 minutes"),
            CapturedNotification(appName: "Mail", title: "Newsletter", body: "This week in Swift"),
        ]
        for n in samples { recordForSnapshot(n) }
    }
}
