import Foundation

/// Soubor s instrukcemi pro Claude (nebo jiné agenty) v projektu či globálně.
struct InstructionFile: Identifiable, Hashable {
    enum Kind: Int, CaseIterable {
        case instructions, agent, command, skill, rule, memory, docs

        var title: String {
            switch self {
            case .instructions: "Instrukce"
            case .agent: "Agenti"
            case .command: "Příkazy"
            case .skill: "Skills"
            case .rule: "Pravidla"
            case .memory: "Paměť Claude"
            case .docs: "Dokumentace"
            }
        }

        var symbol: String {
            switch self {
            case .instructions: "doc.text"
            case .agent: "person.crop.circle"
            case .command: "chevron.left.forwardslash.chevron.right"
            case .skill: "wand.and.stars"
            case .rule: "list.bullet.rectangle"
            case .memory: "brain"
            case .docs: "book"
            }
        }
    }

    var id: URL { url }
    let url: URL
    let kind: Kind
    /// Cesta relativně ke kořeni projektu (nebo ~/.claude).
    let displayPath: String
    /// Název z frontmatteru (agenti, skills), jinak název souboru.
    let name: String
    let summary: String?
}

enum Instructions {
    private static let skipDirs: Set<String> = [".git", ".build", "node_modules", "DerivedData", "Pods", "build", ".swiftpm", "dist", ".venv", "vendor"]
    private static let rootNames: [String: InstructionFile.Kind] = [
        "claude.md": .instructions, "claude.local.md": .instructions, "agents.md": .instructions,
        "gemini.md": .instructions, ".cursorrules": .instructions, "readme.md": .docs,
    ]

    /// Najde instrukce v projektu: kořenové a vnořené CLAUDE.md / AGENTS.md (do hloubky 3),
    /// obsah .claude/ (agenti, příkazy, skills, pravidla), Copilot instrukce, README a paměť Claude Code.
    static func find(in folder: String) -> [InstructionFile] {
        let root = URL(fileURLWithPath: folder)
        var out: [InstructionFile] = []
        let fm = FileManager.default

        // Instrukční soubory v kořeni i ve vnořených složkách.
        func walk(_ dir: URL, depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
            for u in items {
                let name = u.lastPathComponent
                let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    if depth < 3, !skipDirs.contains(name), !(name.hasPrefix(".") && name != ".claude" && name != ".github") {
                        walk(u, depth: depth + 1)
                    }
                    continue
                }
                let lower = name.lowercased()
                var kind = rootNames[lower]
                if kind == .docs && depth > 0 { kind = nil }          // README jen z kořene
                if lower == "copilot-instructions.md" { kind = .instructions }
                if dir.lastPathComponent == ".claude", lower == "claude.md" { kind = .instructions }
                if let kind { out.append(file(u, kind: kind, root: root)) }
            }
        }
        walk(root, depth: 0)

        out += claudeFolder(root.appendingPathComponent(".claude"), root: root)
        out += memory(forProject: folder)
        return sorted(out)
    }

    /// Globální instrukce v ~/.claude (platí pro všechny projekty).
    static func global() -> [InstructionFile] {
        let home = Scanner.claudeDir
        var out: [InstructionFile] = []
        for n in ["CLAUDE.md", "AGENTS.md"] {
            let u = home.appendingPathComponent(n)
            if FileManager.default.fileExists(atPath: u.path) { out.append(file(u, kind: .instructions, root: home)) }
        }
        out += claudeFolder(home, root: home)
        return sorted(out)
    }

    private static func claudeFolder(_ dir: URL, root: URL) -> [InstructionFile] {
        var out: [InstructionFile] = []
        let map: [(String, InstructionFile.Kind)] = [("agents", .agent), ("commands", .command), ("rules", .rule)]
        for (sub, kind) in map {
            for u in markdown(in: dir.appendingPathComponent(sub), recursive: true) { out.append(file(u, kind: kind, root: root)) }
        }
        let skills = dir.appendingPathComponent("skills")
        for u in markdown(in: skills, recursive: true) where u.lastPathComponent == "SKILL.md" {
            out.append(file(u, kind: .skill, root: root))
        }
        return out
    }

    /// Paměť Claude Code pro projekt: ~/.claude/projects/<zakódovaná cesta>/memory/*.md
    static func memory(forProject folder: String) -> [InstructionFile] {
        let encoded = folder.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        let dir = Scanner.claudeDir.appendingPathComponent("projects/\(encoded)/memory")
        return markdown(in: dir, recursive: false).map { u in
            var f = file(u, kind: .memory, root: dir)
            if u.lastPathComponent == "MEMORY.md" {
                f = InstructionFile(url: u, kind: .memory, displayPath: "MEMORY.md", name: "Rejstřík paměti", summary: "Přehled všech uložených poznámek")
            }
            return f
        }
    }

    private static func markdown(in dir: URL, recursive: Bool) -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path) else { return [] }
        if !recursive {
            return ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
        }
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let u as URL in en where u.pathExtension == "md" { out.append(u) }
        return out
    }

    private static func file(_ u: URL, kind: InstructionFile.Kind, root: URL) -> InstructionFile {
        let rel = u.path.hasPrefix(root.path + "/") ? String(u.path.dropFirst(root.path.count + 1)) : u.lastPathComponent
        let head = (try? FileHandle(forReadingFrom: u)).flatMap { h -> String? in
            defer { try? h.close() }
            return (try? h.read(upToCount: 4096)).flatMap { String(data: $0, encoding: .utf8) }
        } ?? ""
        let meta = Markdown.frontmatter(head)
        var name = meta["name"] ?? meta["title"] ?? u.deletingPathExtension().lastPathComponent
        if kind == .skill, meta["name"] == nil { name = u.deletingLastPathComponent().lastPathComponent }
        return InstructionFile(url: u, kind: kind, displayPath: rel, name: name, summary: meta["description"])
    }

    private static func sorted(_ files: [InstructionFile]) -> [InstructionFile] {
        files.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            // Rejstřík paměti patří na začátek její skupiny.
            if ($0.displayPath == "MEMORY.md") != ($1.displayPath == "MEMORY.md") { return $0.displayPath == "MEMORY.md" }
            // Kořenové soubory před vnořenými.
            let a = $0.displayPath.split(separator: "/").count, b = $1.displayPath.split(separator: "/").count
            if a != b { return a < b }
            return $0.displayPath.localizedStandardCompare($1.displayPath) == .orderedAscending
        }
    }
}
