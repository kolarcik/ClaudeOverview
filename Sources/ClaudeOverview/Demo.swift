import Foundation

/// Ukázkový režim (`--demo`) s vymyšlenými projekty pro snímky do README.
/// Nečte nic ze ~/.claude ani z gitu a nic neukládá.
enum Demo {
    static let isOn = CommandLine.arguments.contains("--demo")
    static let root = "/Users/demo/Projects"

    private static let now = Date()
    private static func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    private static func session(_ project: String, _ title: String, start: Double, end: Double,
                                phase: SessionPhase? = nil, prompt: String? = nil, answer: String? = nil,
                                message: String? = nil, question: String? = nil) -> SessionInfo {
        var s = SessionInfo(id: UUID().uuidString, title: title, cwd: "\(root)/\(project)", projectPath: "\(root)/\(project)",
                            branch: "main", start: ago(start), end: ago(end), lastPrompt: prompt, lastAssistantText: answer,
                            entrypoint: "claude-desktop")
        s.phase = phase
        s.phaseSince = phase == nil ? nil : ago(end)
        s.phaseMessage = message
        s.phaseQuestion = question
        s.phaseFromHooks = phase != nil
        s.desktopId = "local_demo"
        return s
    }

    private static func git(_ branch: String = "main", changed: Int = 0, untracked: Int = 0, ahead: Int? = 0) -> GitInfo {
        let files = (0..<changed).map { "Sources/App/File\($0 + 1).swift" } + (0..<untracked).map { "Sources/App/New\($0 + 1).swift" }
        var g = GitInfo(branch: branch, changedFiles: files, ahead: ahead, hasUpstream: ahead != nil,
                        lastCommitSubject: "Úprava navigace", lastCommitDate: ago(30))
        g.untrackedCount = untracked
        return g
    }

    private static func instructions(_ project: String, _ kinds: [(InstructionFile.Kind, String, String, String?)]) -> [InstructionFile] {
        kinds.map { kind, path, name, summary in
            InstructionFile(url: URL(fileURLWithPath: "\(root)/\(project)/\(path)"), kind: kind, displayPath: path, name: name, summary: summary)
        }
    }

    static func projects() -> [Project] {
        let raw: [(String, [SessionInfo], GitInfo?, [InstructionFile])] = [
            ("Atlas", [
                session("Atlas", "Offline režim mapy", start: 3, end: 0, phase: .working,
                        prompt: "Přidej offline režim pro uložené mapy a otestuj ho na iPhonu."),
                session("Atlas", "Ikony a barvy", start: 70, end: 66),
            ], git("feature/offline-maps", changed: 6), instructions("Atlas", [
                (.instructions, "CLAUDE.md", "CLAUDE", nil),
                (.agent, ".claude/agents/ios-tester.md", "ios-tester", "Spustí testy v simulátoru a shrne chyby"),
                (.docs, "README.md", "README", nil),
            ])),
            ("Nebula", [
                session("Nebula", "Synchronizace přes iCloud", start: 5, end: 0.2, phase: .yourTurn,
                        prompt: "Navrhni synchronizaci přes iCloud.",
                        answer: "Mám dvě varianty: CloudKit, nebo synchronizaci přes soubory v iCloud Drive.\n\nKterou variantu mám použít?",
                        question: "Kterou variantu mám použít?"),
            ], git(changed: 3, untracked: 1), instructions("Nebula", [
                (.instructions, "AGENTS.md", "AGENTS", nil),
                (.memory, "MEMORY.md", "Rejstřík paměti", "Přehled všech uložených poznámek"),
            ])),
            ("Pulse", [
                session("Pulse", "Migrace databáze", start: 1, end: 0.05, phase: .permission,
                        message: "Claude needs your permission to use Bash"),
            ], git("fix/migration", changed: 2), []),
            ("Quartz", [
                session("Quartz", "Export do PDF", start: 2, end: 0.6, phase: .done,
                        answer: "Export do PDF je hotový a testy prošly."),
                session("Quartz", "Tisk faktur", start: 120, end: 118),
            ], git("feature/pdf", changed: 4), instructions("Quartz", [
                (.instructions, "CLAUDE.md", "CLAUDE", nil),
                (.command, ".claude/commands/release.md", "release", "Sestaví a vydá novou verzi"),
            ])),
            ("Orbit", [
                session("Orbit", "Nový onboarding", start: 52, end: 48),
            ], git("feature/onboarding", changed: 9, untracked: 3), []),
            ("Lumen", [
                session("Lumen", "Oprava widgetu", start: 30, end: 26),
            ], git(ahead: 2), [(InstructionFile(url: URL(fileURLWithPath: "\(root)/Lumen/README.md"), kind: .docs, displayPath: "README.md", name: "README", summary: nil))]),
            ("Harbor", [
                session("Harbor", "Úprava nastavení", start: 80, end: 76),
                session("Harbor", "Lokalizace do češtiny", start: 200, end: 190),
            ], git(), instructions("Harbor", [(.instructions, "CLAUDE.md", "CLAUDE", nil)])),
            ("Fjord", [
                session("Fjord", "Prototyp hry", start: 300, end: 290),
            ], git("experiment/levels", changed: 3), []),
        ]
        return raw.map { name, sessions, git, instr in
            var p = Project(name: name, path: "\(root)/\(name)", isScratch: false, folder: "\(root)/\(name)",
                            instructions: instr, sessions: sessions, git: git, status: .noGit, stage: 0)
            p.status = Scanner.status(for: p)
            p.stage = Scanner.stage(for: git)
            p.statusReason = Scanner.reason(for: p)
            return p
        }
        .sorted { $0.status != $1.status ? $0.status < $1.status : $0.lastActivity > $1.lastActivity }
    }

    /// Ukázkové rozřazení v Dashboardu.
    static let board: [BoardColumn] = [
        BoardColumn(id: Board.inboxId, title: "Nezařazené", projectIds: ["\(root)/Pulse", "\(root)/Fjord"]),
        BoardColumn(id: "wip", title: "Rozpracované", projectIds: ["\(root)/Atlas", "\(root)/Nebula", "\(root)/Orbit"]),
        BoardColumn(id: "review", title: "K vydání", projectIds: ["\(root)/Quartz", "\(root)/Lumen"]),
        BoardColumn(id: "done", title: "Hotové", projectIds: ["\(root)/Harbor"]),
    ]
}
