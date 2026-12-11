import SwiftUI

/// Stav jedné otevřené session. Z hooks je přesný, bez nich se odhaduje.
enum SessionPhase: String {
    case permission, working, yourTurn, done, open

    var label: String {
        switch self {
        case .permission: "Čeká na povolení"
        case .working: "Pracuje"
        case .yourTurn: "Ptá se tě"
        case .done: "Tvůj tah"
        case .open: "Otevřená"
        }
    }

    var color: Color {
        switch self {
        case .permission: ProjectStatus.permission.color
        case .working: ProjectStatus.running.color
        case .yourTurn: ProjectStatus.waiting.color
        case .done: ProjectStatus.turn.color
        case .open: Color.secondary.opacity(0.7)
        }
    }
}

struct SessionInfo: Identifiable, Hashable {
    let id: String
    var title: String
    var cwd: String
    var projectPath: String
    var branch: String?
    var start: Date
    var end: Date
    var lastPrompt: String?
    var lastAssistantText: String?
    /// Otázka nebo žádost o rozhodnutí na konci poslední odpovědi Claude (z přepisu).
    var lastAssistantQuestion: String?
    /// Totéž z hooku Stop, pokud je k dispozici.
    var phaseQuestion: String?
    var entrypoint: String?
    var phase: SessionPhase?
    var phaseSince: Date?
    var phaseMessage: String?
    var phaseFromHooks = false
    /// ID session v aplikaci Claude (local_…), pokud ji aplikace zná.
    var desktopId: String?
    var archivedInApp = false
    /// Z kolika přepisů je session složená (přesuny mezi složkami, převíjení).
    var mergedParts = 1
    /// Projekt (skupina) z postranního panelu aplikace Claude.
    var appGroupId: String?
    var appGroupName: String?
}

struct GitInfo: Hashable {
    var branch: String?
    var changedFiles: [String]
    var ahead: Int?
    var hasUpstream: Bool
    var lastCommitSubject: String?
    var lastCommitDate: Date?

    var untrackedCount = 0

    var isDirty: Bool { !changedFiles.isEmpty }
    var modifiedCount: Int { changedFiles.count - untrackedCount }
    var onMainBranch: Bool { ["main", "master", "develop"].contains(branch ?? "") }
}

enum ProjectStatus: Int, CaseIterable, Comparable {
    case permission, waiting, running, turn, stale, wip, unpushed, clean, noGit

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .permission: "Čeká na povolení"
        case .running: "Běží"
        case .waiting: "Čeká na tebe"
        case .turn: "Tvůj tah"
        case .stale: "Opuštěno?"
        case .wip: "Rozpracováno"
        case .unpushed: "Nepushnuto"
        case .clean: "Čisto"
        case .noGit: "Bez gitu"
        }
    }

    var color: Color {
        switch self {
        case .permission: Color(red: 0.85, green: 0.19, blue: 0.15)
        case .running: Color(red: 0.18, green: 0.49, blue: 0.96)
        case .waiting: Color(red: 0.91, green: 0.51, blue: 0.05)
        case .turn: Color(red: 0.36, green: 0.47, blue: 0.62)
        case .stale: Color(red: 0.55, green: 0.55, blue: 0.58)
        case .wip: Color(red: 0.48, green: 0.36, blue: 0.90)
        case .unpushed: Color(red: 0.0, green: 0.55, blue: 0.60)
        case .clean: Color(red: 0.18, green: 0.62, blue: 0.32)
        case .noGit: Color(red: 0.70, green: 0.70, blue: 0.72)
        }
    }

    var symbol: String {
        switch self {
        case .permission: "hand.raised.fill"
        case .running: "bolt.fill"
        case .waiting: "questionmark.bubble.fill"
        case .turn: "checkmark.bubble"
        case .stale: "moon.zzz.fill"
        case .wip: "hammer.fill"
        case .unpushed: "arrow.up.circle.fill"
        case .clean: "checkmark.circle.fill"
        case .noGit: "folder"
        }
    }
}

/// Fáze práce odvozené z gitu: 1 rozpracováno, 2 commitnuto, 3 pushnuto, 4 v hlavní větvi.
enum WorkStage {
    static let names = ["Rozpracováno", "Commit", "Push", "V main"]
}

struct Project: Identifiable, Hashable {
    var id: String { path }
    var name: String
    var path: String
    var isScratch: Bool
    /// Projekt založený v aplikaci Claude, bez vlastní složky.
    var isAppGroup = false
    /// Složka projektu na disku (u projektu z aplikace ta, kde jeho sessions nejčastěji běží).
    var folder: String?
    /// CLAUDE.md, AGENTS.md, agenti, příkazy, skills, paměť… (viz Instructions).
    var instructions: [InstructionFile] = []
    var sessions: [SessionInfo]
    var git: GitInfo?
    var status: ProjectStatus
    var stage: Int
    /// Lidsky čitelné vysvětlení, proč má projekt právě tento stav.
    var statusReason = ""

    var lastActivity: Date { sessions.map(\.end).max() ?? .distantPast }
    var latestSession: SessionInfo? { sessions.max { $0.end < $1.end } }
    var liveSessions: [SessionInfo] { sessions.filter { $0.phase != nil }.sorted { ($0.phase?.priority ?? 9) < ($1.phase?.priority ?? 9) } }
}

extension SessionPhase {
    var priority: Int {
        switch self { case .permission: 0; case .yourTurn: 1; case .working: 2; case .done: 3; case .open: 4 }
    }
}
