import Foundation
import Darwin

/// Čte lokální data Claude Code. Formát je interní a nedokumentovaný,
/// proto vše parsujeme tolerantně a neznámé záznamy přeskakujeme.
enum Scanner {
    static let claudeDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    static let staleAfter: TimeInterval = 7 * 24 * 3600
    static let waitingWindow: TimeInterval = 24 * 3600

    // MARK: - Cache podle velikosti a času změny souboru

    private struct CacheEntry { let size: UInt64; let mtime: Date; let session: SessionInfo }
    private static var cache: [String: CacheEntry] = [:]
    private static let lock = NSLock()

    // MARK: - Public

    static func buildProjects() -> [Project] {
        if Demo.isOn { return Demo.projects() }
        let live = scanLive()
        let hooks = scanHooks()
        var sessions = scanTranscripts()
        let desktop = scanDesktopSessions()
        let now = Date()
        for i in sessions.indices {
            let sid = sessions[i].id
            if let d = desktop[sid] {
                sessions[i].desktopId = d.id
                sessions[i].archivedInApp = d.archived
                sessions[i].appGroupId = d.groupId
                sessions[i].appGroupName = d.groupName
                // Složka podle aplikace Claude (po přesunu session je aktuální).
                if let c = d.cwd, !c.isEmpty {
                    sessions[i].cwd = c
                    sessions[i].projectPath = projectRoot(c)
                }
                if let t = d.title, !t.isEmpty { sessions[i].title = t }
            }
            let l = live[sid]
            if let h = hooks[sid] {
                // Hooks jsou přesné, ale bez běžícího procesu jim věříme jen chvíli.
                let fresh = now.timeIntervalSince(h.at) < (h.phase == nil ? 0 : 30 * 60)
                if var phase = h.phase, l != nil || fresh {
                    if phase == .done {
                        // Dokončená odpověď: ptá se Claude na něco, nebo je jen tah na tobě?
                        let q = h.message != nil ? h.question : sessions[i].lastAssistantQuestion
                        sessions[i].phaseQuestion = q
                        phase = q != nil ? .yourTurn : .done
                        if now.timeIntervalSince(h.at) > waitingWindow { phase = .open }
                    }
                    sessions[i].phase = phase
                    sessions[i].phaseSince = h.at
                    sessions[i].phaseMessage = h.message
                    sessions[i].phaseFromHooks = true
                    continue
                }
                if h.phase == nil { continue } // SessionEnd
            }
            if let l {
                let since = l.since ?? sessions[i].end
                let q = sessions[i].lastAssistantQuestion
                sessions[i].phaseQuestion = q
                sessions[i].phase = l.state == .busy ? .working
                    : now.timeIntervalSince(since) >= waitingWindow ? .open
                    : q != nil ? .yourTurn : .done
                sessions[i].phaseSince = since
            }
        }

        sessions = mergeDesktopParts(sessions, desktop: desktop)

        var byPath: [String: [SessionInfo]] = [:]
        var groupNames: [String: String] = [:]
        for s in sessions {
            let key: String
            if let gid = s.appGroupId {
                // Projekt z postranního panelu aplikace Claude má přednost před složkou.
                key = groupPrefix + gid
                groupNames[key] = s.appGroupName
            } else {
                // Ostatní sessions bez projektové složky dáme do jedné skupiny.
                key = isScratch(s.projectPath) ? scratchKey : s.projectPath
            }
            byPath[key, default: []].append(s)
        }

        var projects: [Project] = []
        for (path, list) in byPath {
            let scratch = path == scratchKey
            let appGroup = path.hasPrefix(groupPrefix)
            var folder: String? = scratch ? nil : path
            if appGroup {
                // Nejčastější skutečná složka sessions v projektu (pokud nějaká je).
                let counts = Dictionary(grouping: list.map(\.projectPath).filter { !isScratch($0) }, by: { $0 }).mapValues(\.count)
                folder = counts.max { $0.value < $1.value }?.key
            }
            let git = folder.flatMap { gitInfo($0) }
            var p = Project(
                name: scratch ? "Bez složky" : appGroup ? (groupNames[path] ?? "Projekt") : URL(fileURLWithPath: path).lastPathComponent,
                path: path,
                isScratch: scratch,
                isAppGroup: appGroup,
                folder: folder,
                sessions: list.sorted { $0.end > $1.end },
                git: git,
                status: .noGit,
                stage: 0
            )
            p.status = status(for: p)
            p.stage = stage(for: git)
            p.statusReason = reason(for: p)
            if let folder { p.instructions = Instructions.find(in: folder) }
            projects.append(p)
        }
        return projects.sorted {
            if $0.isScratch != $1.isScratch { return !$0.isScratch }
            if $0.status != $1.status { return $0.status < $1.status }
            return $0.lastActivity > $1.lastActivity
        }
    }

    /// Sloučí přepisy, které patří k jedné session aplikace Claude, do jedné session.
    /// Hlavní je aktuální přepis (určuje projekt a text), čas se bere přes všechny části.
    static func mergeDesktopParts(_ sessions: [SessionInfo], desktop: [String: DesktopSession]) -> [SessionInfo] {
        var out: [SessionInfo] = []
        var parts: [String: [SessionInfo]] = [:]
        for s in sessions {
            if let local = s.desktopId { parts[local, default: []].append(s) } else { out.append(s) }
        }
        for (_, list) in parts {
            guard list.count > 1 else { out += list; continue }
            let current = list.first.flatMap { desktop[$0.id]?.currentCli }
            var main = list.first { $0.id == current } ?? list.max { $0.end < $1.end }!
            main.start = list.map(\.start).min() ?? main.start
            main.end = list.map(\.end).max() ?? main.end
            if main.phase == nil, let live = list.compactMap({ $0.phase == nil ? nil : $0 }).min(by: { $0.phase!.priority < $1.phase!.priority }) {
                main.phase = live.phase; main.phaseSince = live.phaseSince; main.phaseMessage = live.phaseMessage
                main.phaseQuestion = live.phaseQuestion; main.phaseFromHooks = live.phaseFromHooks
            }
            main.mergedParts = list.count
            out.append(main)
        }
        return out
    }

    static func status(for p: Project) -> ProjectStatus {
        let phases = Set(p.sessions.compactMap(\.phase))
        if phases.contains(.permission) { return .permission }
        if phases.contains(.yourTurn) { return .waiting }
        if phases.contains(.working) { return .running }
        if phases.contains(.done) { return .turn }
        let now = Date()
        guard let g = p.git else { return .noGit }
        if g.isDirty {
            return now.timeIntervalSince(p.lastActivity) > staleAfter ? .stale : .wip
        }
        if (g.ahead ?? 0) > 0 || (!g.hasUpstream && !g.onMainBranch) { return .unpushed }
        return .clean
    }

    static func reason(for p: Project) -> String {
        func quoted(_ s: SessionInfo) -> String { "„\(s.title.prefix(60))“" }
        func session(_ ph: SessionPhase) -> SessionInfo? { p.sessions.first { $0.phase == ph } }
        let src = { (s: SessionInfo) in s.phaseFromHooks ? "" : " (odhad bez hooks)" }

        switch p.status {
        case .permission:
            guard let s = session(.permission) else { break }
            let what = s.phaseMessage.map { ": \($0)" } ?? "."
            return "Session \(quoted(s)) čeká na tvoje schválení\(what)"
        case .waiting:
            guard let s = session(.yourTurn) else { break }
            let q = s.phaseQuestion.map { ": „\($0.prefix(140))“" } ?? "."
            return "Claude se v session \(quoted(s)) ptá\(q)\(src(s).isEmpty ? "" : " " + src(s))"
        case .turn:
            guard let s = session(.done) else { break }
            let when = s.phaseSince.map { " \(Fmt.ago($0))" } ?? ""
            return s.phaseFromHooks
                ? "Claude v session \(quoted(s)) dokončil odpověď\(when) a na nic se neptá. Další krok je na tobě."
                : "Session \(quoted(s)) je otevřená a nic nedělá\(src(s))."
        case .running:
            guard let s = session(.working) else { break }
            return "Claude právě pracuje v session \(quoted(s))\(src(s))."
        case .stale, .wip:
            guard let g = p.git else { break }
            var parts: [String] = []
            if g.modifiedCount > 0 { parts.append("\(g.modifiedCount) \(plural(g.modifiedCount, "změněný soubor", "změněné soubory", "změněných souborů"))") }
            if g.untrackedCount > 0 { parts.append("\(g.untrackedCount) \(plural(g.untrackedCount, "nový soubor", "nové soubory", "nových souborů"))") }
            let what = parts.joined(separator: " a ") + " mimo commit"
            let days = Int(Date().timeIntervalSince(p.lastActivity) / 86400)
            if p.status == .stale {
                return "\(what) a \(days) \(plural(days, "den", "dny", "dní")) bez aktivity. Dokončit, nebo zahodit?"
            }
            return "\(what) a Claude na projektu teď nepracuje. Poslední aktivita \(Fmt.ago(p.lastActivity))."
        case .unpushed:
            guard let g = p.git else { break }
            if let a = g.ahead, a > 0 {
                return "\(a) \(plural(a, "commit", "commity", "commitů")) na větvi \(g.branch ?? "?") \(plural(a, "není", "nejsou", "není")) pushnut\(plural(a, "ý", "é", "ých"))."
            }
            return "Větev \(g.branch ?? "?") nemá upstream, takže na remote zatím není."
        case .clean:
            guard let g = p.git else { break }
            return g.hasUpstream
                ? "Vše je commitnuté a větev \(g.branch ?? "?") je synchronizovaná s remote."
                : "Vše je commitnuté. Repozitář nemá nastavený remote."
        case .noGit:
            if p.isAppGroup, p.folder != nil {
                return "Projekt z aplikace Claude, jeho složka není git repozitář. Stav se určuje jen podle sessions."
            }
            if p.isAppGroup {
                return "Projekt z aplikace Claude bez vlastní složky. Stav se určuje jen podle sessions, git se nesleduje."
            }
            return p.isScratch
                ? "Sessions bez projektové složky, git se tu nesleduje."
                : "Složka není git repozitář, stav se určuje jen podle sessions."
        }
        return p.status.label
    }

    /// Najde na konci odpovědi otázku nebo žádost o rozhodnutí a vrátí ten řádek.
    /// Díváme se jen na poslední tři neprázdné řádky mimo bloky kódu.
    static func question(in text: String) -> String? {
        var lines: [String] = []
        var inCode = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("```") { inCode.toggle(); continue }
            if !inCode && !l.isEmpty { lines.append(l) }
        }
        let asks = ["dej vědět", "dej mi vědět", "potvrď", "rozhodni", "let me know", "please confirm"]
        for l in lines.suffix(3).reversed() {
            let plain = l.trimmingCharacters(in: CharacterSet(charactersIn: "*_`>-#) "))
            if plain.hasSuffix("?") || plain.contains("? ") { return clean(l) }
            let lower = plain.lowercased()
            if asks.contains(where: lower.contains) { return clean(l) }
        }
        return nil
    }

    private static func clean(_ l: String) -> String {
        l.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "#>-* "))
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        n == 1 ? one : (2...4).contains(n) ? few : many
    }

    static func stage(for g: GitInfo?) -> Int {
        guard let g else { return 0 }
        if g.isDirty { return 1 }
        if (g.ahead ?? 0) > 0 || !g.hasUpstream { return g.onMainBranch && !g.hasUpstream ? 4 : 2 }
        return g.onMainBranch ? 4 : 3
    }

    static let scratchKey = "__bez-slozky__"
    static let groupPrefix = "__skupina__:"

    static func isScratch(_ path: String) -> Bool {
        path.contains("/scratch-workspaces/") || path == NSHomeDirectory()
    }

    // MARK: - Běžící sessions (~/.claude/sessions/<pid>.json)

    enum LiveState { case busy, idle }
    struct Live { let state: LiveState; let since: Date? }

    static func scanLive() -> [String: Live] {
        let dir = claudeDir.appendingPathComponent("sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [:] }
        var result: [String: Live] = [:]
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sid = obj["sessionId"] as? String else { continue }
            if let pid = (obj["pid"] as? NSNumber)?.int32Value, !processAlive(pid) { continue }
            let state: LiveState = (obj["status"] as? String) == "busy" ? .busy : .idle
            let since = (obj["statusUpdatedAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
            result[sid] = Live(state: state, since: since)
        }
        return result
    }

    static func processAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    // MARK: - Sessions aplikace Claude
    // ~/Library/Application Support/Claude/claude-code-sessions/<účet>/<org>/local_*.json

    struct DesktopSession {
        let id: String; let title: String?; let archived: Bool; var groupId: String?; var groupName: String?
        /// Přepis, který aplikace Claude právě používá (ostatní jsou starší části téže session).
        var currentCli: String?
        var cwd: String?
    }

    /// Projekty z postranního panelu aplikace Claude: local_… → (id skupiny, název).
    /// Uloženo v claude_desktop_config.json → preferences.epitaxyPrefs.dframe-group-scopes.
    static func scanDesktopGroups() -> [String: (id: String, name: String)] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        guard let data = try? Data(contentsOf: url), let root = json(data),
              let prefs = (root["preferences"] as? [String: Any])?["epitaxyPrefs"] as? [String: Any],
              let scopes = prefs["dframe-group-scopes"] as? [String: Any] else { return [:] }
        var result: [String: (id: String, name: String)] = [:]
        for case let scope as [String: Any] in scopes.values {
            var names: [String: String] = [:]
            for case let g as [String: Any] in (scope["groups"] as? [Any]) ?? [] {
                if let id = g["id"] as? String, let name = g["name"] as? String { names[id] = name }
            }
            for (key, value) in (scope["assignments"] as? [String: Any]) ?? [:] {
                guard let gid = value as? String, let name = names[gid] else { continue }
                let local = key.split(separator: ":", maxSplits: 1).last.map(String.init) ?? key
                result[local] = (gid, name)
            }
        }
        return result
    }

    static func scanDesktopSessions() -> [String: DesktopSession] {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [:] }
        var result: [String: DesktopSession] = [:]
        let groups = scanDesktopGroups()
        for case let f as URL in en where f.lastPathComponent.hasPrefix("local_") && f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f), let o = json(data),
                  let id = o["sessionId"] as? String else { continue }
            let g = groups[id]
            let d = DesktopSession(id: id, title: o["title"] as? String, archived: o["isArchived"] as? Bool ?? false,
                                   groupId: g?.id, groupName: g?.name, currentCli: o["cliSessionId"] as? String,
                                   cwd: o["cwd"] as? String)
            for key in ["cliSessionId", "lastAssistantCliSessionId"] {
                if let cli = o[key] as? String, result[cli] == nil { result[cli] = d }
            }
            // Jedna session v aplikaci může mít víc přepisů: vznikají při přesunu do jiné
            // složky nebo při převinutí. Všechny patří k téže session.
            for case let cli as String in (o["priorCliSessionIds"] as? [Any]) ?? [] where result[cli] == nil {
                result[cli] = d
            }
        }
        return result
    }

    // MARK: - Hooks (~/.claude-overview/events.log)

    static let overviewDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude-overview")
    static var eventsLog: URL { overviewDir.appendingPathComponent("events.log") }

    struct HookState {
        let phase: SessionPhase?; let at: Date; let message: String?; let event: String
        var question: String? = nil
    }

    /// Projde log událostí a vrátí poslední významný stav každé session.
    /// Řádek: <unix čas>\t<událost>\t<JSON ze stdin hooku>
    static func scanHooks() -> [String: HookState] {
        guard let data = try? Data(contentsOf: eventsLog), let text = String(data: data, encoding: .utf8) else { return [:] }
        var result: [String: HookState] = [:]
        var lastLine: [String: Substring] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 2)
            guard parts.count == 3, let ts = Double(parts[0]) else { continue }
            let event = String(parts[1])
            let body = Data(parts[2].utf8)
            let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            guard let sid = obj?["session_id"] as? String ?? extract("session_id", from: parts[2]) else { continue }
            lastLine[sid] = line
            let at = Date(timeIntervalSince1970: ts)
            let message = obj?["message"] as? String
            switch event {
            case "UserPromptSubmit", "PreToolUse", "PostToolUse":
                result[sid] = HookState(phase: .working, at: at, message: nil, event: event)
            case "PermissionRequest":
                let tool = obj?["tool_name"] as? String
                result[sid] = HookState(phase: .permission, at: at, message: message ?? tool.map { "Chce použít nástroj \($0)" } ?? "Čeká na schválení nástroje", event: event)
            case "Notification":
                let type = obj?["notification_type"] as? String ?? ""
                if type == "permission_prompt" || type == "elicitation_dialog" || (type.isEmpty && (message ?? "").localizedCaseInsensitiveContains("permission")) {
                    result[sid] = HookState(phase: .permission, at: at, message: message, event: event)
                } else if type == "idle_prompt" || (type.isEmpty && (message ?? "").localizedCaseInsensitiveContains("waiting for your input")) {
                    // Jen potvrzení, že session čeká; čas posledního Stop necháme.
                    if result[sid]?.phase != .done {
                        result[sid] = HookState(phase: .done, at: at, message: nil, event: event)
                    }
                }
            case "Stop":
                let last = obj?["last_assistant_message"] as? String
                result[sid] = HookState(phase: .done, at: at, message: last.map { String($0.prefix(600)) }, event: event,
                                        question: last.flatMap(question(in:)))
            case "SessionStart":
                result[sid] = HookState(phase: .open, at: at, message: nil, event: event)
            case "SessionEnd":
                result[sid] = HookState(phase: nil, at: at, message: nil, event: event)
            default:
                break
            }
        }
        compactIfNeeded(size: data.count, keep: lastLine)
        return result
    }

    private static func extract(_ key: String, from s: Substring) -> String? {
        guard let r = s.range(of: "\"\(key)\"") else { return nil }
        let rest = s[r.upperBound...].drop { $0 == " " || $0 == ":" }
        guard rest.first == "\"" else { return nil }
        return String(rest.dropFirst().prefix { $0 != "\"" })
    }

    /// Když log přeroste 2 MB, ponecháme v něm jen poslední řádek každé session.
    private static func compactIfNeeded(size: Int, keep: [String: Substring]) {
        guard size > 2_000_000 else { return }
        let text = keep.values.sorted().joined(separator: "\n") + "\n"
        let tmp = overviewDir.appendingPathComponent("events.log.tmp")
        if (try? text.write(to: tmp, atomically: true, encoding: .utf8)) != nil {
            _ = try? FileManager.default.replaceItemAt(eventsLog, withItemAt: tmp)
        }
    }

    static var hooksInstalled: Bool {
        let settings = claudeDir.appendingPathComponent("settings.json")
        guard let s = try? String(contentsOf: settings, encoding: .utf8) else { return false }
        return s.contains(".claude-overview/hook.sh")
    }

    // MARK: - Přepisy (~/.claude/projects/<cesta>/<session>.jsonl)

    static func scanTranscripts() -> [SessionInfo] {
        let root = claudeDir.appendingPathComponent("projects")
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [SessionInfo] = []
        for d in dirs {
            guard let files = try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            for f in files where f.pathExtension == "jsonl" {
                let vals = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = UInt64(vals?.fileSize ?? 0)
                let mtime = vals?.contentModificationDate ?? .distantPast
                lock.lock()
                let cached = cache[f.path]
                lock.unlock()
                if let c = cached, c.size == size, c.mtime == mtime {
                    out.append(c.session)
                    continue
                }
                if let s = parseTranscript(f, size: size, mtime: mtime, folderName: d.lastPathComponent) {
                    lock.lock()
                    cache[f.path] = CacheEntry(size: size, mtime: mtime, session: s)
                    lock.unlock()
                    out.append(s)
                }
            }
        }
        return out
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func readLines(_ url: URL, size: UInt64) -> (head: [Data], tail: [Data]) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return ([], []) }
        defer { try? h.close() }
        let headLen = 256 * 1024
        let tailLen: UInt64 = 1024 * 1024
        let head = (try? h.read(upToCount: headLen)) ?? Data()
        var headLines = split(head)
        if UInt64(head.count) < size, !headLines.isEmpty { headLines.removeLast() } // neúplný řádek
        var tailLines: [Data] = []
        if size > UInt64(headLen) {
            let offset = size > tailLen ? size - tailLen : 0
            try? h.seek(toOffset: offset)
            let tail = (try? h.readToEnd()) ?? Data()
            tailLines = split(tail)
            if offset > 0, !tailLines.isEmpty { tailLines.removeFirst() }
        } else {
            tailLines = headLines
        }
        return (headLines, tailLines)
    }

    private static func split(_ data: Data) -> [Data] {
        data.split(separator: 0x0A, omittingEmptySubsequences: true).map { Data($0) }
    }

    private static func parseTranscript(_ url: URL, size: UInt64, mtime: Date, folderName: String) -> SessionInfo? {
        let (head, tail) = readLines(url, size: size)
        let sid = url.deletingPathExtension().lastPathComponent

        var start: Date?
        var firstPrompt: String?
        var cwd: String?
        var entrypoint: String?

        for line in head {
            guard let o = json(line) else { continue }
            if start == nil, let ts = o["timestamp"] as? String { start = iso.date(from: ts) }
            if cwd == nil, let c = o["cwd"] as? String { cwd = c }
            if entrypoint == nil, let e = o["entrypoint"] as? String { entrypoint = e }
            if firstPrompt == nil, o["type"] as? String == "user", o["isMeta"] as? Bool != true,
               let t = userText(o), !t.hasPrefix("<") {
                firstPrompt = t
            }
            if start != nil, cwd != nil, firstPrompt != nil { break }
        }

        var end: Date?
        var title: String?
        var lastPrompt: String?
        var lastAssistant: String?
        var branch: String?
        var relocated: String?

        for line in tail {
            guard let o = json(line) else { continue }
            if let ts = o["timestamp"] as? String, let d = iso.date(from: ts) { end = max(end ?? d, d) }
            // Projekt určuje složka, kde session začala – ne pozdější `cd` (např. do docs/images).
            if cwd == nil, let c = o["cwd"] as? String { cwd = c }
            if let b = o["gitBranch"] as? String, !b.isEmpty { branch = b }
            switch o["type"] as? String {
            case "custom-title": title = o["customTitle"] as? String ?? title
            case "last-prompt": lastPrompt = o["lastPrompt"] as? String ?? lastPrompt
            case "relocated": relocated = o["relocatedCwd"] as? String ?? relocated
            case "assistant":
                if o["isSidechain"] as? Bool != true, let t = assistantText(o) { lastAssistant = t }
            default: break
            }
        }
        // Přejmenování z aplikace se ukládá i vedle přepisu.
        let titleFile = url.deletingPathExtension().appendingPathComponent("custom-title.json")
        if let d = try? Data(contentsOf: titleFile), let o = json(d), let t = o["customTitle"] as? String { title = t }

        guard let startDate = start ?? end else { return nil }
        let path = projectRoot(relocated ?? cwd ?? decodeFolder(folderName))
        let fallback = (firstPrompt ?? lastPrompt ?? "Session").trimmingCharacters(in: .whitespacesAndNewlines)
        return SessionInfo(
            id: sid,
            title: title ?? String(fallback.prefix(70)),
            cwd: cwd ?? path,
            projectPath: path,
            branch: branch,
            start: startDate,
            end: end ?? mtime,
            lastPrompt: lastPrompt ?? firstPrompt,
            lastAssistantText: lastAssistant.map { String($0.prefix(600)) },
            lastAssistantQuestion: lastAssistant.flatMap(question(in:)),
            entrypoint: entrypoint,
            phase: nil,
            phaseSince: nil,
            phaseMessage: nil
        )
    }

    /// Worktree (…/.claude/worktrees/x) patří k projektu nad ním.
    /// Složka projektu pro výchozí složku session: worktree patří k repozitáři nad ním
    /// a podsložka repozitáře (např. Homeki/docs) ke kořeni repozitáře.
    static func projectRoot(_ path: String) -> String {
        var path = path
        for marker in ["/.claude/worktrees/", "/.worktrees/"] {
            if let r = path.range(of: marker) { path = String(path[..<r.lowerBound]); break }
        }
        return repoRoot(path) ?? path
    }

    private static var repoRoots: [String: String?] = [:]
    private static let repoLock = NSLock()

    /// Kořen git repozitáře, ve kterém složka leží (s mezipamětí; git se volá jednou na složku).
    /// Domovská složka ani složky sessions bez projektu se nepřevádějí.
    static func repoRoot(_ path: String) -> String? {
        guard !isScratch(path), path != NSHomeDirectory(), FileManager.default.fileExists(atPath: path) else { return nil }
        repoLock.lock()
        if let cached = repoRoots[path] { repoLock.unlock(); return cached }
        repoLock.unlock()
        let top = run(["rev-parse", "--show-toplevel"], in: path)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = (top?.isEmpty == false && top != NSHomeDirectory()) ? top : nil
        repoLock.lock(); repoRoots[path] = .some(root); repoLock.unlock()
        return root
    }

    static func decodeFolder(_ name: String) -> String {
        name.replacingOccurrences(of: "-", with: "/")
    }

    private static func json(_ d: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    private static func userText(_ o: [String: Any]) -> String? {
        guard let m = o["message"] as? [String: Any] else { return nil }
        if let s = m["content"] as? String { return s }
        if let arr = m["content"] as? [[String: Any]] {
            return arr.first { $0["type"] as? String == "text" }?["text"] as? String
        }
        return nil
    }

    private static func assistantText(_ o: [String: Any]) -> String? {
        guard let m = o["message"] as? [String: Any], let arr = m["content"] as? [[String: Any]] else { return nil }
        let texts = arr.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
        let joined = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    // MARK: - Git

    static func gitInfo(_ path: String) -> GitInfo? {
        guard FileManager.default.fileExists(atPath: path),
              run(["rev-parse", "--is-inside-work-tree"], in: path)?.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        else { return nil }
        let branch = run(["rev-parse", "--abbrev-ref", "HEAD"], in: path)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = run(["status", "--porcelain"], in: path) ?? ""
        let lines = status.split(separator: "\n")
        let files = lines.map { String($0.dropFirst(3)) }
        let untracked = lines.filter { $0.hasPrefix("??") }.count
        let aheadStr = run(["rev-list", "--count", "@{u}..HEAD"], in: path)
        let ahead = aheadStr.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        var subject: String?
        var date: Date?
        if let log = run(["log", "-1", "--format=%ct%x09%s"], in: path) {
            let parts = log.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t", maxSplits: 1)
            if parts.count == 2 {
                date = Double(parts[0]).map { Date(timeIntervalSince1970: $0) }
                subject = String(parts[1])
            }
        }
        var info = GitInfo(branch: branch, changedFiles: files, ahead: ahead, hasUpstream: ahead != nil,
                           lastCommitSubject: subject, lastCommitDate: date)
        info.untrackedCount = untracked
        return info
    }

    static func run(_ args: [String], in dir: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir] + args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Ladicí výpis (--dump)

    static func dump() {
        let t0 = Date()
        let projects = buildProjects()
        print("Načteno za \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")
        for p in projects {
            let g = p.git.map { "větev \($0.branch ?? "?"), změn \($0.changedFiles.count), ahead \($0.ahead.map(String.init) ?? "–")" } ?? "bez gitu"
            print("\(p.name) [\(p.status.label)] fáze \(p.stage) · \(p.sessions.count) sessions · \(g)")
            print("   → \(p.statusReason)")
            if !p.instructions.isEmpty { print("   instrukce: " + p.instructions.map { "\($0.kind.title): \($0.displayPath)" }.joined(separator: ", ")) }
            for s in p.sessions.prefix(4) {
                print("   - \(s.title.prefix(50)) | \(s.phase?.label ?? "-")\(s.phaseFromHooks ? " (hooks)" : "") | \(s.end)")
            }
        }
    }
}
