import Foundation

/// Append-only diagnostics log at ~/Library/Application Support/BellHop/bellhop.log (rotates at 1 MB).
enum DebugLog {
    static let url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BellHop/bellhop.log")

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int), size > 1_000_000 {
            try? fm.removeItem(at: url.appendingPathExtension("old"))
            try? fm.moveItem(at: url, to: url.appendingPathExtension("old"))
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
