import Foundation

/// Instalace hooks přímo z aplikace (totéž co hooks/install.py).
/// Skript hooku je v balíčku aplikace; zkopíruje se do ~/.claude-overview/hook.sh
/// a do ~/.claude/settings.json se přidají příslušné události. Před změnou se uloží záloha.
enum HooksInstaller {
    static let events = ["SessionStart", "UserPromptSubmit", "PostToolUse", "PermissionRequest",
                         "Notification", "Stop", "SessionEnd"]
    static let marker = ".claude-overview/hook.sh"
    static var settingsURL: URL { Scanner.claudeDir.appendingPathComponent("settings.json") }
    static var hookURL: URL { Scanner.overviewDir.appendingPathComponent("hook.sh") }

    enum Failure: LocalizedError {
        case missingScript, unreadableSettings
        var errorDescription: String? {
            switch self {
            case .missingScript: "Skript hooku v aplikaci chybí. Sestav aplikaci znovu přes make-app.sh."
            case .unreadableSettings: "Soubor ~/.claude/settings.json nejde přečíst jako JSON, nic jsem neměnil."
            }
        }
    }

    static func install() throws {
        guard let script = Bundle.main.url(forResource: "hook", withExtension: "sh") else { throw Failure.missingScript }
        let fm = FileManager.default
        try fm.createDirectory(at: Scanner.overviewDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: hookURL.path) { try fm.removeItem(at: hookURL) }
        try fm.copyItem(at: script, to: hookURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookURL.path)

        var settings = try loadSettings()
        var hooks = strip(settings["hooks"] as? [String: Any] ?? [:])
        for ev in events {
            var groups = hooks[ev] as? [[String: Any]] ?? []
            groups.append(["hooks": [["type": "command", "command": "\"$HOME/\(marker)\" \(ev)", "timeout": 5]]])
            hooks[ev] = groups
        }
        settings["hooks"] = hooks
        try save(settings)
    }

    static func uninstall() throws {
        var settings = try loadSettings()
        let hooks = strip(settings["hooks"] as? [String: Any] ?? [:])
        if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }
        try save(settings)
    }

    /// Odebere z hooks jen záznamy Claude Overview, ostatní hooks nechá být.
    private static func strip(_ hooks: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (ev, value) in hooks {
            guard let groups = value as? [[String: Any]] else { out[ev] = value; continue }
            let kept: [[String: Any]] = groups.compactMap { g in
                var g = g
                let list = (g["hooks"] as? [[String: Any]] ?? []).filter { !(($0["command"] as? String) ?? "").contains(marker) }
                guard !list.isEmpty else { return nil }
                g["hooks"] = list
                return g
            }
            if !kept.isEmpty { out[ev] = kept }
        }
        return out
    }

    private static func loadSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadableSettings }
        return obj
    }

    private static func save(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: settingsURL.path) {
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd-HHmmss"
            let backup = settingsURL.deletingLastPathComponent().appendingPathComponent("settings.json.bak-\(f.string(from: Date()))")
            try? fm.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
