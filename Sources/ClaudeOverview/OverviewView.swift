import SwiftUI

enum SidebarItem: Hashable {
    case all
    case board
    case globalInstructions
    case status(ProjectStatus)
    case project(String)
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            List(selection: $store.selection) {
                Section {
                    Label("Přehled", systemImage: "square.grid.2x2").tag(SidebarItem.all)
                    Label("Dashboard", systemImage: "rectangle.split.3x1").tag(SidebarItem.board)
                    Label("Globální instrukce", systemImage: "doc.text").tag(SidebarItem.globalInstructions)
                }
                Section("Stav") {
                    ForEach(ProjectStatus.allCases, id: \.self) { s in
                        let n = store.projects.filter { $0.status == s && !$0.isScratch }.count
                        if n > 0 { row(.status(s), s.label, color: s.color, count: n) }
                    }
                }
                Section("Projekty") {
                    ForEach(store.projects) { p in
                        row(.project(p.id), p.name, color: p.isScratch ? .secondary : p.status.color, count: p.sessions.count)
                            .contextMenu { Button("Skrýt projekt") { store.hide(p) } }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            switch store.selection {
            case .project(let id):
                if let p = store.project(id) { ProjectDetailView(project: p) } else { Text("Projekt nenalezen") }
            case .status(let s):
                OverviewView(filter: s, selection: $store.selection)
            case .board:
                BoardView()
            case .globalInstructions:
                GlobalInstructionsView()
            default:
                OverviewView(filter: nil, selection: $store.selection)
            }
        }
        .onAppear {
            // Ladění: --about otevře rovnou okno O aplikaci.
            if CommandLine.arguments.contains("--about") { openWindow(id: "about") }
            if CommandLine.arguments.contains("--settings") { openSettings() }
            // Ladění: --window-size 1000x700 nastaví velikost hlavního okna.
            if let i = CommandLine.arguments.firstIndex(of: "--window-size"), i + 1 < CommandLine.arguments.count {
                let p = CommandLine.arguments[i + 1].split(separator: "x").compactMap { Double($0) }
                if p.count == 2 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.setContentSize(NSSize(width: p[0], height: p[1]))
                    }
                }
            }
            // Úvodní průvodce při prvním spuštění (nebo ladicí --onboarding).
            if !UserDefaults.standard.bool(forKey: SettingsKey.onboardingDone) || CommandLine.arguments.contains("--onboarding") {
                openWindow(id: "onboarding")
            }
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--open-instruction"), i + 1 < args.count {
                openWindow(value: URL(fileURLWithPath: args[i + 1]))
            }
        }
        .toolbar {
            ToolbarItem {
                Button { store.refresh() } label: {
                    if store.isLoading { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .help("Obnovit")
            }
        }
    }

    private func row(_ item: SidebarItem, _ title: String, color: Color, count: Int) -> some View {
        HStack {
            StatusDot(color: color)
            Text(title)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).font(.caption)
        }
        .tag(item)
    }
}

struct OverviewView: View {
    @EnvironmentObject var store: Store
    @AppStorage(SettingsKey.timelineCollapsed) private var timelineCollapsed = false
    let filter: ProjectStatus?
    @Binding var selection: SidebarItem?

    private var shown: [Project] {
        store.projects.filter { !$0.isScratch && (filter == nil || $0.status == filter) }
    }

    /// Výška okna, podle které se určí, kolik řádků časové osy se vejde.
    @StateObject private var size = ViewSize()

    /// Připnutá osa smí zabrat zhruba třetinu výšky (pevná část panelu má asi 150 pt):
    /// na nejmenším okně 2 řádky, na běžném 3, na velkém 4.
    private var timelineRows: Int { max(1, min(4, Int((size.height * 0.34 - 150) / 30))) }

    var body: some View {
        // Časová osa je připnutá dole, panely nad ní se posouvají. Svislé rozložení dá ose
        // přesně její výšku a projektům zbytek okna, takže se osa nikdy neořízne.
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(filter?.label ?? "Přehled").font(.largeTitle.bold())
                        Text(subtitle).foregroundStyle(.secondary)
                    }

                    if !store.hooksInstalled { HooksBanner() }

                    if filter == nil, !store.attention.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Teď aktivní").font(.headline)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 12, alignment: .top)], spacing: 12) {
                                ForEach(store.attention) { p in AttentionRow(project: p) { selection = .project(p.id) } }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Projekty").font(.headline)
                        if shown.isEmpty { Text("Nic tu není.").foregroundStyle(.secondary) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
                            ForEach(shown) { p in
                                Button { selection = .project(p.id) } label: { ProjectCard(project: p) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Otevřít detail") { selection = .project(p.id) }
                                        Button("Skrýt projekt") { store.hide(p) }
                                    }
                            }
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            Divider()
            // Osa se dá sbalit na jeden řádek (pamatuje se), aby na malém okně nezabírala místo kartám.
            VStack(alignment: .leading, spacing: 10) {
                Button { timelineCollapsed.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(timelineCollapsed ? -90 : 0))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("Časová osa sessions").font(.headline)
                        Text("posledních 14 dní").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timelineCollapsed ? "Rozbalit časovou osu" : "Sbalit časovou osu")
                if !timelineCollapsed {
                    SessionTimeline(projects: store.projects.filter { filter == nil || $0.status == filter },
                                    maxRows: timelineRows)
                }
            }
            .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, timelineCollapsed ? 12 : 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true) // jen tak vysoké, kolik osa potřebuje
            .background(.bar)
            .layoutPriority(1) // osa dostane svou výšku dřív než posuvné projekty
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { size.height = g.size.height }
                .onChange(of: g.size.height) { _, h in size.height = h }
        })
    }

    private var subtitle: String {
        let real = store.projects.filter { !$0.isScratch }.count
        var s = Fmt.count(real, "projekt", "projekty", "projektů") + " · "
            + Fmt.count(store.totalSessions, "session", "sessions", "sessions") + " · "
            + Fmt.count(store.liveCount, "otevřená", "otevřené", "otevřených")
        if let d = store.lastRefresh { s += " · aktualizováno \(Fmt.ago(d))" }
        return s
    }
}

struct AttentionRow: View {
    @EnvironmentObject var store: Store
    let project: Project
    let open: () -> Void
    var body: some View {
        let s = project.liveSessions.first ?? project.latestSession
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: project.status.symbol).foregroundStyle(project.status.color).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(project.name) · \(s?.title ?? "")").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail(s)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                if let s { Button("Otevřít v Claude") { store.openInClaude(s) } }
                Button("Detail", action: open).buttonStyle(.link)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(project.status.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(project.status.color.opacity(0.35)))
    }

    /// Co je u aktivní session nejužitečnější vědět.
    private func detail(_ s: SessionInfo?) -> String {
        guard let s else { return "" }
        switch s.phase {
        case .permission: return s.phaseMessage ?? "Čeká na tvoje schválení."
        case .working: return "Pracuje na: " + (s.lastPrompt ?? s.title)
        case .yourTurn: return "Ptá se: " + (s.phaseQuestion ?? s.phaseMessage ?? "")
        default: return s.phaseMessage ?? s.lastAssistantText ?? s.lastPrompt ?? ""
        }
    }
}

struct ProjectCard: View {
    let project: Project
    static let height: CGFloat = 258

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(project.name).font(.title3.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    StatusPill(status: project.status)
                }
                HStack(spacing: 12) {
                    if let b = project.git?.branch {
                        Label(b, systemImage: "arrow.triangle.branch").font(.caption.monospaced()).lineLimit(1)
                    } else {
                        Label(project.isAppGroup ? "projekt z aplikace" : "bez gitu",
                              systemImage: project.isAppGroup ? "square.stack" : "folder")
                            .font(.caption).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(Fmt.ago(project.lastActivity)).font(.caption).lineLimit(1)
                }
                .foregroundStyle(.secondary)

                StatusReason(project: project, lines: 3)
                    .frame(height: 62, alignment: .top)

                Group {
                    if project.git != nil {
                        StageBar(stage: project.stage, color: project.status.color)
                    } else {
                        Text("Fáze práce se bez gitu nesleduje.")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(height: 24, alignment: .top)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Poslední session").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(project.latestSession?.title ?? "–").font(.callout).lineLimit(1)
                }

                Spacer(minLength: 0)
                Divider()
                HStack(spacing: 14) {
                    Text(sessionsText)
                    if let g = project.git {
                        Text(g.isDirty ? Fmt.count(g.changedFiles.count, "změněný soubor", "změněné soubory", "změněných souborů") : "čistý strom")
                        if let a = g.ahead, a > 0 { Text("\(a) nepushnuto") }
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(height: Self.height - 32, alignment: .top)
        }
        .contentShape(Rectangle())
        .help(project.statusReason)
    }

    private var sessionsText: String {
        let total = Fmt.count(project.sessions.count, "session", "sessions", "sessions")
        let open = project.liveSessions.count
        return open == 0 ? total : total + " · " + Fmt.count(open, "otevřená", "otevřené", "otevřených")
    }
}

struct SessionTimeline: View {
    let projects: [Project]
    /// Kolik řádků projektů je vidět najednou; další se posouvají uvnitř osy.
    var maxRows = 4
    private let days = 14
    private var range: (Date, Date) {
        let end = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400)
        return (end.addingTimeInterval(-Double(days) * 86400), end)
    }

    var body: some View {
        let (from, to) = range
        let rows = projects.filter { $0.lastActivity > from }
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 150, height: 1)
                ForEach(0..<days, id: \.self) { i in
                    let d = from.addingTimeInterval(Double(i) * 86400)
                    Text(i == days - 1 ? "Dnes" : d.formatted(.dateTime.day().month(.defaultDigits)))
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(rows) { p in
                        HStack(spacing: 0) {
                            Text(p.name).font(.callout).lineLimit(1).frame(width: 150, alignment: .leading)
                            GeometryReader { geo in
                                let w = geo.size.width
                                ZStack(alignment: .leading) {
                                    HStack(spacing: 0) {
                                        ForEach(0..<days, id: \.self) { _ in
                                            Rectangle().fill(Color.clear).overlay(alignment: .trailing) {
                                                Rectangle().fill(Color.secondary.opacity(0.12)).frame(width: 1)
                                            }
                                        }
                                    }
                                    ForEach(p.sessions) { s in
                                        let a = max(s.start, from), b = min(max(s.end, s.start.addingTimeInterval(1800)), to)
                                        if b > a {
                                            let x = w * a.timeIntervalSince(from) / to.timeIntervalSince(from)
                                            let bw = max(4, w * b.timeIntervalSince(a) / to.timeIntervalSince(from))
                                            RoundedRectangle(cornerRadius: 4)
                                                .fill(color(for: s))
                                                .frame(width: bw, height: 14)
                                                .offset(x: x)
                                                .help("\(s.title)\n\(s.start.formatted()) – \(s.end.formatted())")
                                        }
                                    }
                                }
                            }
                            .frame(height: 26)
                        }
                    }
                }
            }
            // Víc projektů se posouvá uvnitř osy, aby připnutý panel nezabral okno.
            .frame(height: CGFloat(min(rows.count, maxRows)) * 30)
            HStack(spacing: 16) {
                legend(ProjectStatus.running.color, "běží")
                legend(ProjectStatus.waiting.color, "ptá se tě")
                legend(ProjectStatus.turn.color, "tvůj tah")
                legend(ProjectStatus.permission.color, "čeká na povolení")
                legend(Color.secondary.opacity(0.45), "ukončená")
            }
            .padding(.leading, 150).padding(.top, 8)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func color(for s: SessionInfo) -> Color {
        s.phase?.color ?? Color.secondary.opacity(0.45)
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 10, height: 10); Text(t) }
            .font(.caption)
    }
}

struct HooksBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle.fill").foregroundStyle(.blue).font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text("Stav sessions se jen odhaduje").font(.subheadline.weight(.semibold))
                Text("Pro přesný stav (pracuje, čeká na povolení, tvůj tah) nainstaluj hooks: spusť hooks/install.py ze složky aplikace.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Výška pohledu měřená přes GeometryReader (bez makra @State, které Command Line Tools nemají).
@MainActor
final class ViewSize: ObservableObject {
    @Published var height: CGFloat = 900
}
