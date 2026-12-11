import SwiftUI

struct ProjectDetailView: View {
    @EnvironmentObject var store: Store
    let project: Project

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    StatusReason(project: project).font(.callout)
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 24) {
                        if let s = project.latestSession { whereYouLeft(s) }
                        if project.folder != nil {
                            InstructionList(files: project.instructions,
                                            empty: "Projekt nemá CLAUDE.md, AGENTS.md ani jiné instrukce pro agenty.")
                        }
                        sessionsList
                    }
                    .frame(maxWidth: .infinity)
                    if let g = project.git {
                        VStack(alignment: .leading, spacing: 20) {
                            phaseBox(g)
                            changesBox(g)
                        }
                        .frame(width: 320)
                    }
                }
            }
            .padding(28)
        }
        .navigationTitle(project.name)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(project.name).font(.largeTitle.bold())
            StatusPill(status: project.status)
            Text(locationText)
                .font(project.folder == nil ? .callout : .callout.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if let f = project.folder {
                Button("Otevřít ve Finderu") { store.revealInFinder(f) }
            }
            Button { store.hide(project) } label: { Label("Skrýt projekt", systemImage: "eye.slash") }
                .help("Skryje projekt ze všech přehledů. Vrátíš ho v Nastavení → Skryté projekty.")
        }
    }

    private var locationText: String {
        let folder = project.folder?.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        guard project.isAppGroup else { return folder ?? "" }
        return folder.map { "projekt z aplikace Claude · \($0)" } ?? "projekt z aplikace Claude"
    }

    private func whereYouLeft(_ s: SessionInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Kde jsi skončil").font(.headline)
                Text("\(s.title) · \(Fmt.ago(s.end))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let p = s.lastPrompt {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tvůj poslední prompt").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(p).lineLimit(4).textSelection(.enabled)
                }
            }
            if let a = (s.phase == .yourTurn || s.phase == .done ? s.phaseMessage : nil) ?? s.lastAssistantText {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Poslední odpověď Claude").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(a).lineLimit(8).textSelection(.enabled)
                }
            }
            HStack {
                Button(s.desktopId != nil ? "Otevřít v Claude" : "Převzít do Claude") { store.openInClaude(s) }.buttonStyle(.borderedProminent)
                Button("Pokračovat v Terminálu") { store.resumeInTerminal(s) }
                Button("Kopírovat příkaz") { store.copyResumeCommand(s) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var sessionsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sessions (\(project.sessions.count))").font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(project.sessions.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider() }
                    SessionRow(session: s)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2)))
        }
    }

    private func phaseBox(_ g: GitInfo) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Fáze práce").font(.headline)
                ForEach(0..<WorkStage.names.count, id: \.self) { i in
                    HStack(spacing: 10) {
                        Circle()
                            .strokeBorder(i < project.stage ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 2)
                            .background(Circle().fill(i < project.stage ? project.status.color : .clear))
                            .frame(width: 14, height: 14)
                        Text(WorkStage.names[i]).fontWeight(i == project.stage - 1 ? .semibold : .regular)
                            .foregroundStyle(i < project.stage ? .primary : .secondary)
                    }
                }
                Divider()
                Label(g.branch ?? "?", systemImage: "arrow.triangle.branch").font(.callout.monospaced())
                if let a = g.ahead { Text(a > 0 ? "\(a) commitů nepushnuto" : "Synchronizováno s remote").font(.caption).foregroundStyle(.secondary) }
                else { Text("Větev nemá upstream").font(.caption).foregroundStyle(.secondary) }
                if let subj = g.lastCommitSubject, let d = g.lastCommitDate {
                    Text("Poslední commit \(Fmt.ago(d)): \(subj)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private func changesBox(_ g: GitInfo) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Necommitnuté změny (\(g.changedFiles.count))").font(.headline)
                if g.changedFiles.isEmpty { Text("Žádné").foregroundStyle(.secondary) }
                ForEach(g.changedFiles.prefix(12), id: \.self) { f in
                    Text(f).font(.caption.monospaced()).lineLimit(1).truncationMode(.head)
                }
                if g.changedFiles.count > 12 { Text("a \(g.changedFiles.count - 12) dalších").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

struct SessionRow: View {
    @EnvironmentObject var store: Store
    let session: SessionInfo

    var body: some View {
        HStack(spacing: 12) {
            StatusDot(color: color, size: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).fontWeight(session.phase != nil ? .semibold : .regular).lineLimit(1)
                if let msg = session.phaseMessage, session.phase == .permission {
                    Text(msg).font(.caption).foregroundStyle(ProjectStatus.permission.color).lineLimit(1)
                }
                Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let ph = session.phase {
                Text(ph.label).font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.15), in: Capsule())
            }
            if session.archivedInApp {
                Text("Archivovaná").font(.caption).foregroundStyle(.secondary)
            }
            Button { store.openInClaude(session) } label: {
                Label(session.desktopId != nil ? "Otevřít v Claude" : "Převzít do Claude", systemImage: "arrow.up.forward.app")
            }
            .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.small)
            .help(session.desktopId != nil ? "Otevřít v Claude" : "Převzít do Claude")
            Button { store.resumeInTerminal(session) } label: {
                Label("Pokračovat v Terminálu", systemImage: "terminal")
            }
            .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.small)
            .help("Pokračovat v Terminálu")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(session.phase == .permission || session.phase == .yourTurn ? color.opacity(0.07) : .clear)
    }

    private var color: Color {
        session.phase?.color ?? Color.secondary.opacity(0.5)
    }

    private var meta: String {
        var parts: [String] = []
        if let b = session.branch, b != "HEAD" { parts.append(b) }
        if let e = session.entrypoint {
            parts.append(["claude-desktop": "aplikace Claude", "cli": "terminál", "claude-vscode": "VS Code"][e] ?? e)
        }
        let start = session.start.formatted(.dateTime.day().month(.defaultDigits))
        let end = session.end.formatted(.dateTime.day().month(.defaultDigits))
        parts.append(start == end ? start : "\(start) – \(end)")
        parts.append("naposledy \(Fmt.ago(session.end))")
        return parts.joined(separator: " · ")
    }
}
