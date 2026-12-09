@preconcurrency import AVFoundation
import AppKit
import BellHopCore

struct SoundItem: Identifiable, Hashable {
    enum Source: String { case builtin, system, custom }
    let id: String          // "<source>:<name>"
    let name: String
    let source: Source
    let url: URL
}

@MainActor
final class SoundLibrary: ObservableObject {
    @Published private(set) var items: [SoundItem] = []

    let supportDir: URL
    let builtinDir: URL
    let customDir: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BellHop", isDirectory: true)
        supportDir = base
        builtinDir = base.appendingPathComponent("Builtin", isDirectory: true)
        customDir = base.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
        _ = try? ToneSynth.ensurePresets(in: builtinDir)
        reload()
    }

    func reload() {
        var list: [SoundItem] = []
        for p in ToneSynth.presets {
            list.append(SoundItem(id: "builtin:\(p.name)", name: p.name, source: .builtin,
                                  url: builtinDir.appendingPathComponent("\(p.name).wav")))
        }
        list += scan(URL(fileURLWithPath: "/System/Library/Sounds"), source: .system)
        list += scan(customDir, source: .custom)
        items = list
    }

    func item(for id: String) -> SoundItem? { items.first { $0.id == id } }

    var builtin: [SoundItem] { items.filter { $0.source == .builtin } }
    var system: [SoundItem] { items.filter { $0.source == .system } }
    var custom: [SoundItem] { items.filter { $0.source == .custom } }

    /// Copies an audio file into the custom library. Returns the new item id.
    @discardableResult
    func importFile(_ url: URL) throws -> String {
        let dest = uniqueURL(for: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension)
        try FileManager.default.copyItem(at: url, to: dest)
        reload()
        return "custom:\(dest.deletingPathExtension().lastPathComponent)"
    }

    /// Saves downloaded audio into the custom library under a readable name. Returns the new item id.
    @discardableResult
    func importData(_ data: Data, name: String, ext: String) throws -> String {
        let dest = uniqueURL(for: String(name.prefix(60)), ext: ext.isEmpty ? "mp3" : ext)
        try data.write(to: dest, options: .atomic)
        reload()
        return "custom:\(dest.deletingPathExtension().lastPathComponent)"
    }

    func delete(_ item: SoundItem) {
        guard item.source == .custom else { return }
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }

    /// Renders typed text to speech and saves it as a custom sound.
    func createSpokenSound(text: String, voiceID: String, name: String) async throws -> String {
        let synth = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        if !voiceID.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voiceID) { utterance.voice = v }
        let safeName = name.trimmingCharacters(in: .whitespaces).isEmpty ? text : name
        let dest = uniqueURL(for: String(safeName.prefix(40)), ext: "caf")

        var file: AVAudioFile?
        var failure: Error?
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var finished = false
            synth.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    if !finished { finished = true; cont.resume() }
                    return
                }
                do {
                    if file == nil {
                        file = try AVAudioFile(forWriting: dest, settings: pcm.format.settings,
                                               commonFormat: pcm.format.commonFormat,
                                               interleaved: pcm.format.isInterleaved)
                    }
                    try file?.write(from: pcm)
                } catch {
                    failure = error
                    if !finished { finished = true; cont.resume() }
                }
            }
        }
        _ = synth // keep alive until done
        file = nil
        if let failure { throw failure }
        reload()
        return "custom:\(dest.deletingPathExtension().lastPathComponent)"
    }

    // MARK: - Private

    private func scan(_ dir: URL, source: SoundItem.Source) -> [SoundItem] {
        let exts: Set<String> = ["aiff", "aif", "wav", "mp3", "caf", "m4a"]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                return SoundItem(id: "\(source.rawValue):\(name)", name: name, source: source, url: url)
            }
    }

    private func uniqueURL(for base: String, ext: String) -> URL {
        let cleaned = base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var url = customDir.appendingPathComponent(cleaned).appendingPathExtension(ext)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = customDir.appendingPathComponent("\(cleaned) \(i)").appendingPathExtension(ext)
            i += 1
        }
        return url
    }
}
