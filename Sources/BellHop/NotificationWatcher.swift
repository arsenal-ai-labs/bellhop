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
        guard AXObserverCreate(pid, callback, &obs) == .success, let obs else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                  kAXUIElementDestroyedNotification, kAXValueChangedNotification] {
            AXObserverAddNotification(obs, el, n as CFString, refcon)
        }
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
        for w in AX.windows(app) { collectBanners(w, depth: 0, into: &found) }

        let keys = Set(found.map(\.key))
        let newOnes = found.filter { !visible.contains($0.key) }
        visible = keys

        // First scan after attaching: remember what's already on screen, don't play.
        guard seeded else { seeded = true; return }
        // Many "new" items at once means the user opened the Notification Center panel
        // and is looking at history — not fresh notifications.
        if newOnes.count > 3 { return }

        let now = Date()
        lastFired = lastFired.filter { now.timeIntervalSince($0.value) < 30 }
        for item in newOnes {
            if let t = lastFired[item.key], now.timeIntervalSince(t) < 5 { continue }
            lastFired[item.key] = now
            onBanner?(item.raw)
        }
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
