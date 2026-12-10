import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude Code").font(.headline)
                Text(summary)
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            Divider()
            group("Aktivní", store.attention)
            group("Nedávné", Array(store.projects.filter { !$0.isScratch && ![.permission, .waiting, .running, .turn].contains($0.status) }
                .sorted { $0.lastActivity > $1.lastActivity }.prefix(4)))
            Divider()
            HStack {
                Button("Otevřít přehled") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button {
                    openWindow(id: "about")
                    NSApp.activate(ignoringOtherApps: true)
                } label: { Label("O aplikaci", systemImage: "info.circle") }
                .labelStyle(.iconOnly).help("O aplikaci Claude Overview")
                SettingsLink { Label("Nastavení", systemImage: "gearshape") }
                    .labelStyle(.iconOnly).help("Nastavení")
                Button("Ukončit") { NSApp.terminate(nil) }
            }
            .padding(12)
        }
        .frame(width: 340)
    }

    private var summary: String {
        let waiting = store.waitingCount
        let running = store.projects.filter { $0.status == .running }.count
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) čeká na tebe") }
        if running > 0 { parts.append("\(running) běží") }
        return parts.isEmpty ? "Nic nečeká, nic neběží" : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func group(_ title: String, _ list: [Project]) -> some View {
        if !list.isEmpty {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
            ForEach(list) { p in
                HStack(spacing: 10) {
                    StatusDot(color: p.status.color, size: 9)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).font(.callout.weight(.semibold))
                        Text(p.status.label + " · " + (p.liveSessions.first?.phaseMessage ?? p.latestSession?.title ?? ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(Fmt.ago(p.lastActivity)).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture { if let s = p.liveSessions.first ?? p.latestSession { store.openInClaude(s) } }
                .help("\(p.statusReason)\nKliknutím otevřeš v Claude")
            }
        }
    }
}
