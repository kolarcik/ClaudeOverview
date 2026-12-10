import SwiftUI

enum SettingsKey {
    static let showInMenuBar = "showInMenuBar"
}

/// Nastavení aplikace (⌘,).
struct SettingsView: View {
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true

    var body: some View {
        Form {
            Section {
                Toggle("Zobrazovat v řádku nabídek", isOn: $showInMenuBar)
                Text("Ikona v řádku nabídek ukazuje, kolik sessions na tebe čeká, a po kliknutí rychlý přehled aktivních projektů. Když ji vypneš, Claude Overview zůstane dostupný z Docku.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
