import AppKit
import BellHopCore
import SwiftUI

struct MenuContent: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                Text("BellHop").font(.headline)
                Spacer()
                Toggle("", isOn: $model.enabled).toggleStyle(.switch).labelsHidden()
            }

            if !model.axTrusted {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Accessibility access needed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("BellHop reads notification banners to know which sound to play.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Grant Access…") { model.requestAccessibility() }
                }
                .padding(8)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            Text("Recent").font(.caption).foregroundStyle(.secondary)
            if model.log.isEmpty {
                Text("No notifications yet").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(model.log.prefix(5)) { entry in
                    RecentRow(entry: entry)
                }
            }

            Divider()

            HStack {
                Button("Settings…") { OpenSettings.request() }
                    .keyboardShortcut(",")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}

private struct RecentRow: View {
    @EnvironmentObject var model: AppModel
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.notification.appName.isEmpty ? "Unknown app" : entry.notification.appName) · \(entry.notification.title)")
                    .font(.callout).lineLimit(1)
                Text(entry.ruleName.map { "♪ \($0)" } ?? "No rule matched")
                    .font(.caption).foregroundStyle(entry.ruleName == nil ? .secondary : Color.accentColor)
            }
            Spacer()
            if entry.ruleName == nil {
                Button {
                    model.createRule(from: entry.notification)
                    OpenSettings.request()
                } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.borderless)
                .help("Create rule for this")
            }
        }
    }
}
