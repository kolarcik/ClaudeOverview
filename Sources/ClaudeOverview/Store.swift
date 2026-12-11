import SwiftUI

@MainActor
final class Store: ObservableObject {
    /// Projekty k zobrazení: bez ručně skrytých a (podle nastavení) bez archivovaných.
    @Published var projects: [Project] = []
    /// Všechno, co Scanner našel, před filtrováním.
    @Published private(set) var allProjects: [Project] = []
    @Published private(set) var hiddenProjectIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: SettingsKey.hiddenProjects) ?? [])
    @Published var lastRefresh: Date?
    @Published var isLoading = false
    @Published var selection: SidebarItem? = CommandLine.arguments.contains("--board") ? .board : .all
    @Published var hooksInstalled = Demo.isOn || Scanner.hooksInstalled
    @Published var globalInstructions: [InstructionFile] = []
    private var timer: Timer?
    private var watcher: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    private var pendingSelection: String? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--project"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        watchEvents()
        // Změna v Nastavení (archivované, skryté projekty) se projeví hned.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.applyFilters()
                AppAppearance.apply()
            }
        }
        DispatchQueue.main.async { AppAppearance.apply() }
    }

    // MARK: Skryté a archivované

    var showArchived: Bool { UserDefaults.standard.bool(forKey: SettingsKey.showArchived) }

    /// Archivované sessions (v aplikaci Claude) a projekty, které mají jen archivované sessions,
    /// se ve výchozím stavu nezobrazují. Ručně skryté projekty se nezobrazují nikdy.
    func applyFilters() {
        let ids = Demo.isOn ? [] : Set(UserDefaults.standard.stringArray(forKey: SettingsKey.hiddenProjects) ?? [])
        if ids != hiddenProjectIds { hiddenProjectIds = ids }
        let archived = showArchived
        let filtered: [Project] = allProjects.compactMap { p in
            if ids.contains(p.id) { return nil }
            guard !archived else { return p }
            var q = p
            q.sessions = p.sessions.filter { !$0.archivedInApp }
            return q.sessions.isEmpty ? nil : q
        }
        if filtered != projects { projects = filtered }
        if case .project(let id) = selection, !filtered.contains(where: { $0.id == id }) { selection = .all }
    }

    /// Kolik sessions je teď skrytých, protože jsou archivované.
    var hiddenArchivedCount: Int {
        showArchived ? 0 : allProjects.filter { !hiddenProjectIds.contains($0.id) }
            .reduce(0) { $0 + $1.sessions.filter(\.archivedInApp).count }
    }

    var hiddenProjects: [(id: String, name: String)] {
        hiddenProjectIds.map { id in (id, allProjects.first { $0.id == id }?.name ?? URL(fileURLWithPath: id).lastPathComponent) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    func hide(_ p: Project) { setHidden(hiddenProjectIds.union([p.id])) }
    func unhide(_ id: String) { setHidden(hiddenProjectIds.subtracting([id])) }

    private func setHidden(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids).sorted(), forKey: SettingsKey.hiddenProjects)
        applyFilters()
    }

    /// Při zápisu hooku do logu obnovíme stav hned (s krátkým zpožděním, ať se události nahromadí).
    private func watchEvents() {
        watcher?.cancel()
        try? FileManager.default.createDirectory(at: Scanner.overviewDir, withIntermediateDirectories: true)
        let path = Scanner.eventsLog.path
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            if src.data.contains(.delete) || src.data.contains(.rename) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.watchEvents() }
            }
            self.pending?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refresh(force: true) }
            self.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    private var rerun = false

    func refresh(force: Bool = false) {
        guard !isLoading else { if force { rerun = true }; return }
        isLoading = true
        Task.detached(priority: .utility) {
            let result = Scanner.buildProjects()
            let global = Demo.isOn ? [] : Instructions.global()
            await MainActor.run {
                self.allProjects = result
                self.applyFilters()
                self.globalInstructions = global
                if let name = self.pendingSelection, let p = result.first(where: { $0.name == name }) {
                    self.selection = .project(p.id)
                    self.pendingSelection = nil
                }
                self.lastRefresh = Date()
                self.isLoading = false
                self.hooksInstalled = Demo.isOn || Scanner.hooksInstalled
                if self.rerun { self.rerun = false; self.refresh() }
            }
        }
    }

    var attention: [Project] { projects.filter { [.permission, .waiting, .running, .turn].contains($0.status) } }
    var waitingCount: Int { projects.filter { $0.status == .waiting || $0.status == .permission }.count }
    var totalSessions: Int { projects.reduce(0) { $0 + $1.sessions.count } }
    var liveCount: Int { projects.reduce(0) { $0 + $1.liveSessions.count } }

    func project(_ id: String) -> Project? { projects.first { $0.id == id } }

    // MARK: Akce

    func resumeInTerminal(_ s: SessionInfo) {
        let cmd = "cd \(shellQuote(s.cwd)) && claude --resume \(s.id)"
        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"\nend tell"
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
    }

    /// Otevře session přímo v aplikaci Claude. Session z aplikace se jen zobrazí,
    /// session spuštěná v terminálu se do aplikace převezme (claude://resume).
    func openInClaude(_ s: SessionInfo) {
        var c = URLComponents()
        c.scheme = "claude"
        if let local = s.desktopId {
            c.host = "code"
            c.path = "/continue"
            c.queryItems = [URLQueryItem(name: "session", value: local), URLQueryItem(name: "source", value: "url_external")]
        } else {
            c.host = "resume"
            c.queryItems = [URLQueryItem(name: "session", value: s.id)]
        }
        if let url = c.url { NSWorkspace.shared.open(url) }
    }

    func copyResumeCommand(_ s: SessionInfo) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("cd \(shellQuote(s.cwd)) && claude --resume \(s.id)", forType: .string)
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

enum Fmt {
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "cs_CZ")
        f.unitsStyle = .full
        return f
    }()
    /// „1 změněný soubor“, „3 změněné soubory“, „7 změněných souborů“.
    static func count(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        "\(n) " + Scanner.plural(n, one, few, many)
    }
    static func ago(_ d: Date) -> String {
        Date().timeIntervalSince(d) < 60 ? "právě teď" : relative.localizedString(for: d, relativeTo: Date())
    }
}
