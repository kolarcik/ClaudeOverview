import SwiftUI

/// Jednoduchý blokový parser Markdownu pro instrukce (CLAUDE.md, AGENTS.md, agenti, skills).
/// Nadpisy, odstavce, seznamy (i úkolové), citace, bloky kódu, tabulky, oddělovače
/// a YAML frontmatter. Řádkové formátování (tučné, kód, odkazy) řeší AttributedString.
enum Markdown {
    enum Block: Hashable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case listItem(indent: Int, marker: String, text: String)
        case quote(String)
        case code(language: String, text: String)
        case table(rows: [[String]])
        case rule
        case frontmatter([(String, String)])

        static func == (a: Block, b: Block) -> Bool { a.hashValue == b.hashValue }
        func hash(into h: inout Hasher) {
            switch self {
            case .heading(let l, let t): h.combine(0); h.combine(l); h.combine(t)
            case .paragraph(let t): h.combine(1); h.combine(t)
            case .listItem(let i, let m, let t): h.combine(2); h.combine(i); h.combine(m); h.combine(t)
            case .quote(let t): h.combine(3); h.combine(t)
            case .code(let l, let t): h.combine(4); h.combine(l); h.combine(t)
            case .table(let r): h.combine(5); h.combine(r)
            case .rule: h.combine(6)
            case .frontmatter(let kv): h.combine(7); kv.forEach { h.combine($0.0); h.combine($0.1) }
            }
        }
    }

    /// Klíče a hodnoty z YAML frontmatteru (jen jednoduché „klíč: hodnota“).
    static func frontmatter(_ text: String) -> [String: String] {
        Dictionary(frontmatterPairs(text).pairs, uniquingKeysWith: { a, _ in a })
    }

    private static func frontmatterPairs(_ text: String) -> (pairs: [(String, String)], rest: Substring) {
        guard text.hasPrefix("---\n") || text.hasPrefix("---\r\n") else { return ([], Substring(text)) }
        let body = text.dropFirst(4)
        guard let end = body.range(of: "\n---") else { return ([], Substring(text)) }
        var pairs: [(String, String)] = []
        for line in body[..<end.lowerBound].split(separator: "\n") {
            guard let c = line.firstIndex(of: ":") else { continue }
            let k = line[..<c].trimmingCharacters(in: .whitespaces)
            var v = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
            if v.count >= 2, (v.hasPrefix("\"") && v.hasSuffix("\"")) || (v.hasPrefix("'") && v.hasSuffix("'")) {
                v = String(v.dropFirst().dropLast())
            }
            if !k.isEmpty, !k.hasPrefix(" ") { pairs.append((k, v)) }
        }
        var rest = body[end.upperBound...]
        if let nl = rest.firstIndex(of: "\n") { rest = rest[rest.index(after: nl)...] } else { rest = "" }
        return (pairs, rest)
    }

    static func parse(_ text: String) -> [Block] {
        let (pairs, rest) = frontmatterPairs(text.replacingOccurrences(of: "\r\n", with: "\n"))
        var blocks: [Block] = pairs.isEmpty ? [] : [.frontmatter(pairs)]
        let lines = rest.components(separatedBy: "\n")
        var i = 0
        var para: [String] = []

        func flush() {
            if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: " "))); para = [] }
        }

        while i < lines.count {
            let line = lines[i]
            let t = line.trimmingCharacters(in: .whitespaces)

            if t.hasPrefix("```") || t.hasPrefix("~~~") {
                flush()
                let fence = String(t.prefix(3))
                let lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { code.append(lines[i]); i += 1 }
                blocks.append(.code(language: lang, text: code.joined(separator: "\n")))
                i += 1
                continue
            }
            if t.isEmpty { flush(); i += 1; continue }
            if let h = heading(t) { flush(); blocks.append(h); i += 1; continue }
            if t == "---" || t == "***" || t == "___" { flush(); blocks.append(.rule); i += 1; continue }
            if t.hasPrefix("|") {
                flush()
                var rows: [[String]] = []
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let r = lines[i].trimmingCharacters(in: .whitespaces)
                    let cells = r.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    // Oddělovací řádek |---|:---:| vynecháme.
                    if !cells.allSatisfy({ $0.allSatisfy { "-:".contains($0) } && !$0.isEmpty }) { rows.append(cells) }
                    i += 1
                }
                blocks.append(.table(rows: rows))
                continue
            }
            if t.hasPrefix(">") {
                flush()
                var q: [String] = []
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    q.append(String(lines[i].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                blocks.append(.quote(q.joined(separator: " ")))
                continue
            }
            if let item = listItem(line) { flush(); blocks.append(item); i += 1; continue }
            para.append(t)
            i += 1
        }
        flush()
        return blocks
    }

    private static func heading(_ t: String) -> Block? {
        let hashes = t.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), t.dropFirst(hashes).first == " " else { return nil }
        return .heading(level: hashes, text: t.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> Block? {
        let spaces = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let t = line.trimmingCharacters(in: .whitespaces)
        var marker: String?
        var text = ""
        if let f = t.first, "-*+".contains(f), t.dropFirst().first == " " {
            marker = "•"; text = String(t.dropFirst(2))
            if text.hasPrefix("[ ] ") { marker = "☐"; text = String(text.dropFirst(4)) }
            else if text.lowercased().hasPrefix("[x] ") { marker = "☑"; text = String(text.dropFirst(4)) }
        } else {
            let digits = t.prefix { $0.isNumber }
            if !digits.isEmpty, digits.count <= 3 {
                let after = t.dropFirst(digits.count)
                if after.hasPrefix(". ") || after.hasPrefix(") ") { marker = "\(digits)."; text = String(after.dropFirst(2)) }
            }
        }
        guard let marker else { return nil }
        return .listItem(indent: spaces / 2, marker: marker, text: text)
    }

    /// Řádkové formátování (tučné, kurzíva, `kód`, odkazy).
    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Vykreslení Markdownu jako čitelného dokumentu.
struct MarkdownView: View {
    let blocks: [Markdown.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in block(b) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func block(_ b: Markdown.Block) -> some View {
        switch b {
        case .heading(let level, let text):
            Text(Markdown.inline(text))
                .font(level == 1 ? .title.bold() : level == 2 ? .title2.bold() : level == 3 ? .title3.weight(.semibold) : .headline)
                .padding(.top, level <= 2 ? 10 : 4)
            if level <= 2 { Divider() }
        case .paragraph(let text):
            Text(Markdown.inline(text)).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        case .listItem(let indent, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(.secondary).frame(minWidth: 14, alignment: .trailing)
                Text(Markdown.inline(text)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .quote(let text):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.6)).frame(width: 3)
                Text(Markdown.inline(text)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case .code(let language, let text):
            VStack(alignment: .leading, spacing: 4) {
                if !language.isEmpty { Text(language).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                ScrollView(.horizontal) {
                    Text(text).font(.system(.callout, design: .monospaced)).fixedSize()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        case .table(let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(Markdown.inline(cell)).fontWeight(r == 0 ? .semibold : .regular)
                            }
                        }
                        if r == 0 { Divider() }
                    }
                }
                .padding(12)
            }
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        case .rule:
            Divider().padding(.vertical, 4)
        case .frontmatter(let pairs):
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, kv in
                    GridRow {
                        Text(kv.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(kv.1).font(.caption).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

// MARK: - Okno s instrukcí

@MainActor
final class InstructionViewerModel: ObservableObject {
    @Published var text = ""
    @Published var blocks: [Markdown.Block] = []
    @Published var showSource = false
    @Published var modified: Date?

    func load(_ url: URL) {
        text = (try? String(contentsOf: url, encoding: .utf8)) ?? "Soubor se nepodařilo načíst."
        blocks = Markdown.parse(text)
        modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}

/// Samostatné okno s naformátovaným souborem instrukcí (otevírá se přes openWindow(value: URL)).
struct InstructionViewer: View {
    let url: URL
    @StateObject private var model = InstructionViewerModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Picker("Zobrazení", selection: $model.showSource) {
                    Text("Formátovaně").tag(false)
                    Text("Zdroj").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Button { model.load(url) } label: { Image(systemName: "arrow.clockwise") }.help("Načíst znovu")
                Button("Otevřít v editoru") { NSWorkspace.shared.open(url) }
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "folder") }
                    .help("Zobrazit ve Finderu")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            ScrollView {
                Group {
                    if model.showSource {
                        Text(model.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        MarkdownView(blocks: model.blocks)
                    }
                }
                .padding(24)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 560, idealWidth: 760, minHeight: 420, idealHeight: 760)
        .navigationTitle(url.lastPathComponent)
        .onAppear { model.load(url) }
    }

    private var subtitle: String {
        var s = url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        if let m = model.modified { s += " · upraveno \(Fmt.ago(m))" }
        return s
    }
}

// MARK: - Seznam instrukcí

/// Seznam souborů s instrukcemi seskupený podle druhu; kliknutí otevře naformátovaný náhled.
struct InstructionList: View {
    @Environment(\.openWindow) private var openWindow
    let files: [InstructionFile]
    let empty: String
    var title = "Instrukce a agenti"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(title) (\(files.count))").font(.headline)
            if files.isEmpty {
                Text(empty).font(.callout).foregroundStyle(.secondary)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(InstructionFile.Kind.allCases, id: \.self) { kind in
                        let group = files.filter { $0.kind == kind }
                        if !group.isEmpty {
                            Text(kind.title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
                            ForEach(group) { f in row(f) }
                        }
                    }
                }
                .padding(.bottom, 6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2)))
            }
        }
    }

    private func row(_ f: InstructionFile) -> some View {
        Button { openWindow(value: f.url) } label: {
            HStack(spacing: 12) {
                Image(systemName: f.kind.symbol).foregroundStyle(Color.accentColor).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.name).fontWeight(.medium).lineLimit(1)
                    Text(f.summary ?? f.displayPath).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                if f.summary != nil {
                    Text(f.displayPath).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Otevřít \(f.displayPath)")
    }
}

/// Globální instrukce z ~/.claude, které platí pro všechny projekty.
struct GlobalInstructionsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Globální instrukce").font(.largeTitle.bold())
                    Text("Soubory v ~/.claude, které Claude Code používá ve všech projektech.").foregroundStyle(.secondary)
                }
                InstructionList(files: store.globalInstructions,
                                empty: "V ~/.claude není CLAUDE.md, AGENTS.md ani žádní vlastní agenti, příkazy nebo skills.",
                                title: "Soubory")
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Globální instrukce")
    }
}
