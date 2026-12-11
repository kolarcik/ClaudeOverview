import SwiftUI

enum SettingsKey {
    static let showInMenuBar = "showInMenuBar"
    static let showArchived = "showArchived"
    static let hiddenProjects = "hiddenProjects"
    static let onboardingDone = "onboardingDone"
    static let timelineCollapsed = "timelineCollapsed"
    static let appearance = "appearance"
}

/// Vzhled aplikace: podle systému, nebo napevno světlý či tmavý.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Podle systému"
        case .light: "Světlý"
        case .dark: "Tmavý"
        }
    }

    static var current: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: SettingsKey.appearance) ?? "") ?? .system
    }

    /// Nastaví vzhled celé aplikace (všechna okna i okénko v řádku nabídek).
    @MainActor static func apply() {
        switch current {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Stav akce s hooks (instalace, odebrání) pro Nastavení i úvodní průvodce.
@MainActor
final class HooksModel: ObservableObject {
    @Published var message: String?
    @Published var failed = false

    func install(_ store: Store) {
        run(store, success: "Hooks jsou nainstalované. Projeví se v nově spuštěných sessions.") { try HooksInstaller.install() }
    }

    func uninstall(_ store: Store) {
        run(store, success: "Hooks jsou odebrané. Stav sessions se bude jen odhadovat.") { try HooksInstaller.uninstall() }
    }

    private func run(_ store: Store, success: String, _ action: () throws -> Void) {
        do {
            try action()
            failed = false
            message = success
        } catch {
            failed = true
            message = error.localizedDescription
        }
        store.hooksInstalled = Scanner.hooksInstalled
    }
}

/// Nastavení aplikace (⌘,).
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true
    @AppStorage(SettingsKey.showArchived) private var showArchived = false
    @AppStorage(SettingsKey.onboardingDone) private var onboardingDone = false
    @AppStorage(SettingsKey.appearance) private var appearance = AppAppearance.system.rawValue
    @StateObject private var hooks = HooksModel()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Obecné") {
                Toggle("Zobrazovat v řádku nabídek", isOn: $showInMenuBar)
                Text("Ikona v řádku nabídek ukazuje, kolik sessions na tebe čeká, a po kliknutí rychlý přehled aktivních projektů. Když ji vypneš, Claude Overview zůstane dostupný z Docku.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Section("Vzhled") {
                Picker("Motiv", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }

            Section("Zobrazení") {
                Toggle("Zobrazovat archivované sessions a projekty", isOn: $showArchived)
                Text("Sessions, které máš v aplikaci Claude archivované, a projekty, které mají jen archivované sessions, jsou ve výchozím stavu skryté.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Section("Skryté projekty") {
                if store.hiddenProjects.isEmpty {
                    Text("Žádné. Projekt skryješ pravým tlačítkem na jeho kartě nebo v postranním panelu.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(store.hiddenProjects, id: \.id) { p in
                        HStack {
                            Text(p.name)
                            Spacer()
                            Button("Zobrazit") { store.unhide(p.id) }
                        }
                    }
                }
            }

            Section("Hooks pro přesný stav") {
                LabeledContent("Stav") {
                    Label(store.hooksInstalled ? "Nainstalované" : "Nenainstalované",
                          systemImage: store.hooksInstalled ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(store.hooksInstalled ? .green : .orange)
                }
                HStack {
                    Button(store.hooksInstalled ? "Přeinstalovat" : "Nainstalovat") { hooks.install(store) }
                    if store.hooksInstalled { Button("Odebrat") { hooks.uninstall(store) } }
                }
                if let m = hooks.message {
                    Text(m).font(.caption).foregroundStyle(hooks.failed ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                Button("Zobrazit úvodního průvodce") {
                    onboardingDone = false
                    openWindow(id: "onboarding")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}
