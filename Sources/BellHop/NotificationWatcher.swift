import ApplicationServices
import AppKit
import BellHopCore

/// Watches the Notification Center UI process via Accessibility and reports newly shown banners.
@MainActor
final class NotificationWatcher {
    static let notificationCenterBundleID = "com.apple.notificationcenterui"

    var onBanner: ((RawBanner) -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var pid: pid_t = 0
    private var pollTimer: Timer?
    private var scanScheduled = false
    private var seeded = false

    /// Keys visible in the previous scan.
    private var visible: Set<String> = []
    /// Last time each key fired, to absorb animation flicker.
    private var lastFired: [String: Date] = [:]

    private(set) var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        attachIfNeeded()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.attachIfNeeded()
                self?.scan()
            }
        }
    }

    func stop() {
        isRunning = false
        pollTimer?.invalidate(); pollTimer = nil
        detach()
    }

    /// Debounced scan triggered by AX events.
    func setNeedsScan() {
        guard !scanScheduled else { return }
        scanScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            MainActor.assumeIsolated {
                self?.scanScheduled = false
                self?.scan()
            }
        }
    }

    func dumpTree() -> String {
        attachIfNeeded()
        guard let app = appElement else { return "Notification Center process not found.\n" }
        var out = "Notification Center pid \(pid)\n"
        AX.dump(app, into: &out)
        return out
    }

    // MARK: - Attach

    private func attachIfNeeded() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.notificationCenterBundleID).first else {
            detach(); return
        }
        if app.processIdentifier == pid, observer != nil { return }
        detach()
        pid = app.processIdentifier
        let el = AXUIElementCreateApplication(pid)
        appElement = el
        seeded = false

        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<NotificationWatcher>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.setNeedsScan() }
        }
        let created = AXObserverCreate(pid, callback, &obs)
        guard created == .success, let obs else {
            DebugLog.write("attach: AXObserverCreate(pid \(pid)) failed: \(created.rawValue)")
            return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var results: [String] = []
        for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                  kAXUIElementDestroyedNotification, kAXValueChangedNotification] {
            let r = AXObserverAddNotification(obs, el, n as CFString, refcon)
            results.append("\(n)=\(r.rawValue)")
        }
        DebugLog.write("attach: pid \(pid) trusted=\(AXIsProcessTrusted()) observers: \(results.joined(separator: " "))")
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
    }

    private func detach() {
        if let obs = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        observer = nil
        appElement = nil
        pid = 0
    }

    // MARK: - Scan

    private func scan() {
        guard isRunning, let app = appElement else { return }
        var found: [(key: String, raw: RawBanner)] = []
        let roots = AX.windows(app) + AX.children(app)
        var seenRoots: [AXUIElement] = []
        for w in roots where !seenRoots.contains(where: { CFEqual($0, w) }) {
            seenRoots.append(w)
            collectBanners(w, depth: 0, into: &found)
        }
        // Dedupe banners reachable from both windows and children.
        var uniq = Set<String>()
        found = found.filter { uniq.insert($0.key).inserted }

        if !roots.isEmpty { autoDump(app, rootCount: seenRoots.count, bannerCount: found.count) }

        let keys = Set(found.map(\.key))
        let newOnes = found.filter { !visible.contains($0.key) }
        visible = keys

        // First scan after attaching: remember what's already on screen, don't play.
        if !newOnes.isEmpty || !seeded {
            DebugLog.write("scan: roots=\(seenRoots.count) banners=\(found.count) new=\(newOnes.count) seeded=\(seeded)")
        }
        guard seeded else { seeded = true; return }
        // Many "new" items at once means the user opened the Notification Center panel
        // and is looking at history — not fresh notifications.
        if newOnes.count > 3 { DebugLog.write("scan: ignoring \(newOnes.count) new (panel open?)"); return }

        let now = Date()
        lastFired = lastFired.filter { now.timeIntervalSince($0.value) < 30 }
        for item in newOnes {
            if let t = lastFired[item.key], now.timeIntervalSince(t) < 5 { continue }
            lastFired[item.key] = now
            DebugLog.write("banner: stacking=\(item.raw.stackingIdentifier.debugDescription) desc=\(item.raw.description.debugDescription) texts=\(item.raw.texts.map { "\($0.identifier)=\($0.value)" })")
            onBanner?(item.raw)
        }
    }

    private var lastDump = Date.distantPast

    /// While anything is on screen, keep a fresh tree dump for diagnosing layouts (max every 2s).
    private func autoDump(_ app: AXUIElement, rootCount: Int, bannerCount: Int) {
        guard Date().timeIntervalSince(lastDump) > 2 else { return }
        lastDump = Date()
        var out = "pid \(pid) roots=\(rootCount) banners=\(bannerCount) at \(Date())\n"
        AX.dump(app, into: &out)
        let url = DebugLog.url.deletingLastPathComponent().appendingPathComponent("ax-auto-dump.txt")
        try? out.write(to: url, atomically: true, encoding: .utf8)
    }

    private func isBanner(_ el: AXUIElement) -> Bool {
        let sub = AX.subrole(el)
        if sub.hasPrefix("AXNotificationCenter") && sub != "AXNotificationCenterBannerStack" { return true }
        if AX.string(el, "AXStackingIdentifier") != nil && AX.role(el) == kAXGroupRole { return true }
        return false
    }

    private func collectBanners(_ el: AXUIElement, depth: Int, into out: inout [(key: String, raw: RawBanner)]) {
        guard depth < 16 else { return }
        if isBanner(el) {
            var texts: [(identifier: String, value: String)] = []
            collectTexts(el, depth: 0, into: &texts)
            let raw = RawBanner(
                stackingIdentifier: AX.string(el, "AXStackingIdentifier") ?? "",
                description: AX.string(el, kAXDescriptionAttribute) ?? "",
                texts: texts
            )
            let key = raw.stackingIdentifier + "|" + raw.description + "|" +
                texts.map(\.value).filter { !BannerParser.looksLikeTimestamp($0) }.joined(separator: "|")
            if key.count > 2 { out.append((key, raw)) }
            return
        }
        for c in AX.children(el) { collectBanners(c, depth: depth + 1, into: &out) }
    }

    private func collectTexts(_ el: AXUIElement, depth: Int, into out: inout [(identifier: String, value: String)]) {
        guard depth < 8 else { return }
        if AX.role(el) == kAXStaticTextRole {
            let v = AX.string(el, kAXValueAttribute) ?? AX.string(el, kAXDescriptionAttribute) ?? ""
            if !v.isEmpty { out.append((AX.string(el, kAXIdentifierAttribute) ?? "", v)) }
        }
        for c in AX.children(el) { collectTexts(c, depth: depth + 1, into: &out) }
    }
}
