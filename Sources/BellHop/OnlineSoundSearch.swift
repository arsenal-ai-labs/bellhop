import AVFoundation
import AppKit
import BellHopCore
import CryptoKit
import SwiftUI

/// Searches myinstants.com, previews results, and downloads them into the custom library.
@MainActor
final class OnlineSoundSearch: ObservableObject {
    @Published var query = ""
    @Published private(set) var results: [OnlineSound] = []
    @Published private(set) var total: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var busy: Set<String> = []          // sound ids downloading
    @Published private(set) var added: [String: String] = [:]   // sound id -> library id
    @Published private(set) var durations: [String: Double] = [:]

    /// Pre-populated instance used by `--snapshot-query`.
    static var snapshotInstance: OnlineSoundSearch?

    private var nextPage: URL?
    private var page = 1
    private var lastQuery = ""
    private let maxBytes = 5 * 1024 * 1024

    var canLoadMore: Bool { nextPage != nil && !isLoading }

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpAdditionalHeaders = ["User-Agent": "BellHop/0.1 (macOS)"]
        return URLSession(configuration: c)
    }()

    private var cacheDir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("app.bellhop.BellHop/online", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        lastQuery = q
        page = 1
        results = []
        total = nil
        nextPage = nil
        await fetch(page: 1)
    }

    func loadMore() async {
        guard canLoadMore else { return }
        await fetch(page: page + 1)
    }

    private func fetch(page p: Int) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let (data, resp) = try await session.data(from: MyInstants.apiURL(query: lastQuery, page: p))
            try check(resp)
            let parsed = try MyInstants.parseAPI(data)
            DebugLog.write("online: api q=\(lastQuery.debugDescription) page=\(p) results=\(parsed.results.count)")
            append(parsed.results)
            total = parsed.total
            nextPage = parsed.next
            page = p
        } catch {
            DebugLog.write("online: api failed: \(error)")
            // API unavailable: fall back to the HTML search page (no total / paging info).
            do {
                let (data, resp) = try await session.data(from: MyInstants.htmlSearchURL(query: lastQuery, page: p))
                try check(resp)
                let parsed = MyInstants.parseSearchHTML(String(decoding: data, as: UTF8.self))
                append(parsed)
                nextPage = parsed.isEmpty ? nil : MyInstants.htmlSearchURL(query: lastQuery, page: p + 1)
                page = p
            } catch {
                self.error = "Search failed: \(error.localizedDescription)"
            }
        }
        if results.isEmpty && error == nil { error = "No sounds found for “\(lastQuery)”." }
    }

    private func append(_ new: [OnlineSound]) {
        let existing = Set(results.map(\.id))
        results += new.filter { !existing.contains($0.id) }
    }

    // MARK: - Preview / add

    func preview(_ sound: OnlineSound, player: AudioPlayer) async {
        guard let url = await download(sound) else { return }
        player.play(url: url, volume: 1)
    }

    func add(_ sound: OnlineSound, to library: SoundLibrary) async {
        guard let url = await download(sound), let data = try? Data(contentsOf: url) else { return }
        do {
            let id = try library.importData(data, name: sound.name, ext: url.pathExtension)
            added[sound.id] = id
        } catch {
            self.error = "Couldn't save “\(sound.name)”: \(error.localizedDescription)"
        }
    }

    /// Downloads (or reuses a cached copy of) a sound file. Validates type and size.
    private func download(_ sound: OnlineSound) async -> URL? {
        let ext = sound.soundURL.pathExtension.isEmpty ? "mp3" : sound.soundURL.pathExtension.lowercased()
        let hash = SHA256.hash(data: Data(sound.soundURL.absoluteString.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let local = cacheDir.appendingPathComponent("\(hash).\(ext)")
        if FileManager.default.fileExists(atPath: local.path) { return local }

        busy.insert(sound.id)
        defer { busy.remove(sound.id) }
        do {
            let (data, resp) = try await session.data(from: sound.soundURL)
            try check(resp)
            let type = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            guard type.hasPrefix("audio/") || type.contains("octet-stream") else {
                throw NSError(domain: "BellHop", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not an audio file (\(type))"])
            }
            guard data.count <= maxBytes else {
                throw NSError(domain: "BellHop", code: 2, userInfo: [NSLocalizedDescriptionKey: "File is larger than 5 MB"])
            }
            try data.write(to: local, options: .atomic)
            if let f = try? AVAudioFile(forReading: local) {
                durations[sound.id] = Double(f.length) / f.processingFormat.sampleRate
            }
            return local
        } catch {
            self.error = "Download failed for “\(sound.name)”: \(error.localizedDescription)"
            return nil
        }
    }

    private func check(_ resp: URLResponse) throws {
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw NSError(domain: "BellHop", code: h.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "HTTP \(h.statusCode)"])
        }
    }
}

struct OnlineSoundsSection: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: SoundLibrary
    @StateObject private var search = OnlineSoundSearch.snapshotInstance ?? OnlineSoundSearch()

    var body: some View {
        Section {
            HStack {
                TextField("Search", text: $search.query, prompt: Text("e.g. airhorn, bruh, ding"))
                    .onSubmit { Task { await search.search() } }
                Button("Search") { Task { await search.search() } }
                    .disabled(search.query.trimmingCharacters(in: .whitespaces).isEmpty || search.isLoading)
            }
            if search.isLoading && search.results.isEmpty {
                ProgressView().controlSize(.small)
            }
            if let error = search.error {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(search.results) { sound in
                row(sound)
            }
            if search.canLoadMore {
                Button("Load more") { Task { await search.loadMore() } }
            }
        } header: {
            HStack {
                Text("Find online")
                Spacer()
                if let total = search.total { Text("\(total) results").foregroundStyle(.secondary) }
                Link("myinstants.com", destination: MyInstants.base).font(.caption)
            }
        } footer: {
            Text("Sounds are uploaded by myinstants.com users. Download them for personal use only.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ sound: OnlineSound) -> some View {
        HStack {
            Button { Task { await search.preview(sound, player: model.player) } } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless)
            .help("Preview")

            VStack(alignment: .leading, spacing: 1) {
                Text(sound.name).lineLimit(1)
                if let d = search.durations[sound.id] {
                    Text(String(format: "%.1fs", d))
                        .font(.caption)
                        .foregroundStyle(d > 4 ? .orange : .secondary)
                        .help(d > 4 ? "Long for a notification sound" : "")
                }
            }
            Spacer()
            if search.busy.contains(sound.id) {
                ProgressView().controlSize(.small)
            } else if search.added[sound.id] != nil {
                Label("Added", systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(.green).font(.caption)
            } else {
                Button("Add") { Task { await search.add(sound, to: library) } }
            }
            if let page = sound.pageURL {
                Link(destination: page) { Image(systemName: "arrow.up.right.square") }
                    .help("Open on myinstants.com")
            }
        }
    }
}
