import SwiftUI

// MARK: - Model

/// Sloupec dashboardu (kanbanu) s pořadím projektů.
struct BoardColumn: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var projectIds: [String]
}

/// Rozřazení projektů do sloupců. Ukládá se do ~/.claude-overview/board.json,
/// aby přežilo restart a šlo ho později sdílet i s jinými zařízeními.
@MainActor
final class Board: ObservableObject {
    /// Do tohoto sloupce padají nové projekty. Nejde smazat, jen přejmenovat.
    static let inboxId = "inbox"

    @Published private(set) var columns: [BoardColumn]
    @Published var targetedColumn: String?
    @Published var editingColumn: String?
    @Published var editingTitle = ""

    private let url = Scanner.overviewDir.appendingPathComponent("board.json")

    init() {
        if Demo.isOn { columns = Demo.board; return }
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([BoardColumn].self, from: data), !saved.isEmpty {
            columns = saved
        } else {
            columns = [
                BoardColumn(id: Board.inboxId, title: "Nezařazené", projectIds: []),
                BoardColumn(id: UUID().uuidString, title: "Plánuji", projectIds: []),
                BoardColumn(id: UUID().uuidString, title: "Rozpracované", projectIds: []),
                BoardColumn(id: UUID().uuidString, title: "Odložené", projectIds: []),
                BoardColumn(id: UUID().uuidString, title: "Hotové", projectIds: []),
            ]
        }
        if !columns.contains(where: { $0.id == Board.inboxId }) {
            columns.insert(BoardColumn(id: Board.inboxId, title: "Nezařazené", projectIds: []), at: 0)
        }
    }

    /// Sloupce s projekty, které právě existují. Projekty, které ještě nikam nepatří,
    /// se ukážou v Nezařazených (nejnovější nahoře).
    func layout(for projects: [Project]) -> [(column: BoardColumn, projects: [Project])] {
        let byId = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let placed = Set(columns.flatMap(\.projectIds))
        let unplaced = projects.filter { !placed.contains($0.id) }.sorted { $0.lastActivity > $1.lastActivity }
        return columns.map { col in
            var list = col.projectIds.compactMap { byId[$0] }
            if col.id == Board.inboxId { list += unplaced }
            return (col, list)
        }
    }

    func column(of projectId: String) -> String {
        columns.first { $0.projectIds.contains(projectId) }?.id ?? Board.inboxId
    }

    /// Přesune projekt do sloupce, před zadaný projekt (nebo na konec).
    func move(_ projectId: String, to columnId: String, before: String? = nil) {
        guard projectId != before else { return }
        for i in columns.indices { columns[i].projectIds.removeAll { $0 == projectId } }
        guard let c = columns.firstIndex(where: { $0.id == columnId }) else { return }
        if let before, let idx = columns[c].projectIds.firstIndex(of: before) {
            columns[c].projectIds.insert(projectId, at: idx)
        } else {
            columns[c].projectIds.append(projectId)
        }
        save()
    }

    func addColumn() {
        let col = BoardColumn(id: UUID().uuidString, title: "Nový sloupec", projectIds: [])
        columns.append(col)
        startRename(col)
        save()
    }

    func startRename(_ col: BoardColumn) {
        editingTitle = col.title
        editingColumn = col.id
    }

    func commitRename() {
        guard let id = editingColumn, let i = columns.firstIndex(where: { $0.id == id }) else { return }
        let t = editingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { columns[i].title = t }
        editingColumn = nil
        save()
    }

    /// Smaže sloupec; jeho projekty se vrátí do Nezařazených.
    func delete(_ col: BoardColumn) {
        guard col.id != Board.inboxId, let i = columns.firstIndex(where: { $0.id == col.id }) else { return }
        let ids = columns[i].projectIds
        columns.remove(at: i)
        if let inbox = columns.firstIndex(where: { $0.id == Board.inboxId }) {
            columns[inbox].projectIds += ids
        }
        save()
    }

    func shift(_ col: BoardColumn, by offset: Int) {
        guard let i = columns.firstIndex(where: { $0.id == col.id }) else { return }
        let j = i + offset
        guard columns.indices.contains(j) else { return }
        columns.swapAt(i, j)
        save()
    }

    func canShift(_ col: BoardColumn, by offset: Int) -> Bool {
        guard let i = columns.firstIndex(where: { $0.id == col.id }) else { return false }
        return columns.indices.contains(i + offset)
    }

    private func save() {
        guard !Demo.isOn else { return }
        try? FileManager.default.createDirectory(at: Scanner.overviewDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(columns) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - Pohled

struct BoardView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var board: Board

    private var projects: [Project] { store.projects.filter { !$0.isScratch } }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dashboard").font(.largeTitle.bold())
                    Text("Přetáhni projekty do sloupců podle toho, kde s nimi jsi. Rozřazení se pamatuje.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { board.addColumn() } label: { Label("Přidat sloupec", systemImage: "plus") }
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(board.layout(for: projects), id: \.column.id) { item in
                        BoardColumnView(column: item.column, projects: item.projects)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle("Dashboard")
    }
}

struct BoardColumnView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var board: Board
    let column: BoardColumn
    let projects: [Project]

    static let width: CGFloat = 280
    private var targeted: Bool { board.targetedColumn == column.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(projects) { p in
                        BoardCard(project: p)
                            .draggable(p.id) { BoardCard(project: p).frame(width: Self.width - 24).opacity(0.85) }
                            .dropDestination(for: String.self) { ids, _ in
                                guard let id = ids.first else { return false }
                                board.move(id, to: column.id, before: p.id)
                                return true
                            }
                    }
                    if projects.isEmpty {
                        Text("Přetáhni sem projekt")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(.secondary.opacity(0.5)))
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(12)
        .frame(width: Self.width, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(targeted ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(targeted ? Color.accentColor : .clear, lineWidth: 2))
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            board.move(id, to: column.id)
            return true
        } isTargeted: { on in
            if on { board.targetedColumn = column.id } else if board.targetedColumn == column.id { board.targetedColumn = nil }
        }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            if board.editingColumn == column.id {
                TextField("Název sloupce", text: $board.editingTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { board.commitRename() }
                Button("Hotovo") { board.commitRename() }.controlSize(.small)
            } else {
                Text(column.title).font(.headline).lineLimit(1)
                    .onTapGesture(count: 2) { board.startRename(column) }
                    .help("Dvojklikem přejmenuješ")
                Text("\(projects.count)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                Spacer()
                Menu {
                    Button("Přejmenovat") { board.startRename(column) }
                    Button("Posunout doleva") { board.shift(column, by: -1) }.disabled(!board.canShift(column, by: -1))
                    Button("Posunout doprava") { board.shift(column, by: 1) }.disabled(!board.canShift(column, by: 1))
                    Divider()
                    Button("Smazat sloupec", role: .destructive) { board.delete(column) }
                        .disabled(column.id == Board.inboxId)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Možnosti sloupce \(column.title)")
            }
        }
        .frame(height: 28)
    }
}

/// Karta projektu v kanbanu: kliknutím otevře detail, přetažením se přesune.
struct BoardCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var board: Board
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(project.name).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                StatusPill(status: project.status)
            }
            Text(project.statusReason)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if project.git != nil {
                StageBar(stage: project.stage, color: project.status.color, showLabels: false)
            }
            HStack(spacing: 10) {
                if let b = project.git?.branch {
                    Label(b, systemImage: "arrow.triangle.branch").lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(Fmt.ago(project.lastActivity)).lineLimit(1)
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            // Barevný proužek stavu vlevo, aby byl stav vidět i v plném sloupci.
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
                .fill(project.status.color).frame(width: 4)
        }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2)))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture { store.selection = .project(project.id) }
        .contextMenu {
            Button("Otevřít detail") { store.selection = .project(project.id) }
            if let s = project.liveSessions.first ?? project.latestSession {
                Button("Otevřít v Claude") { store.openInClaude(s) }
            }
            Button("Skrýt projekt") { store.hide(project) }
            Divider()
            Menu("Přesunout do") {
                ForEach(board.columns) { col in
                    Button(col.title) { board.move(project.id, to: col.id) }
                        .disabled(board.column(of: project.id) == col.id)
                }
            }
        }
        .help(project.statusReason)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Otevře detail projektu. Přesunout do jiného sloupce můžeš z kontextové nabídky.")
    }
}
