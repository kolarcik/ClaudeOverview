import SwiftUI

/// Úvodní průvodce při prvním spuštění: nabídne instalaci hooks a ikonu v řádku nabídek.
/// Znovu ho otevřeš z Nastavení.
struct OnboardingView: View {
    @EnvironmentObject var store: Store
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true
    @AppStorage(SettingsKey.onboardingDone) private var onboardingDone = false
    @StateObject private var hooks = HooksModel()
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 16) {
                        if let icon = BundleImage.named("icon-1024") {
                            Image(nsImage: icon).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Vítej v Claude Overview").font(.title.bold())
                            Text("Přehled rozdělaných projektů a sessions v Claude Code. Dvě volby a můžeš začít.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    step(number: 1, title: "Přesný stav sessions", symbol: "bolt.horizontal.circle") {
                        Text("Hooks dávají Claude Overview vědět, kdy Claude pracuje, kdy se tě ptá a kdy čeká na povolení. Bez nich se stav jen odhaduje.")
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Instalace přidá do ~/.claude/settings.json několik hooks, které jen zapisují události do ~/.claude-overview. Před změnou se uloží záloha a v Nastavení je můžeš kdykoli odebrat.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 10) {
                            if store.hooksInstalled {
                                Label("Hooks jsou nainstalované", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else {
                                Button("Nainstalovat hooks") { hooks.install(store) }.buttonStyle(.borderedProminent)
                                Text("nebo přeskoč, zvládneš to později v Nastavení").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let m = hooks.message, hooks.failed {
                            Text(m).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    step(number: 2, title: "Ikona v řádku nabídek", symbol: "menubar.rectangle") {
                        Toggle("Zobrazovat Claude Overview v řádku nabídek", isOn: $showInMenuBar)
                        Text("Ukazuje počet sessions, které na tebe čekají, a po kliknutí rychlý přehled aktivních projektů.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }

                    Label("Projekty si můžeš rozřadit do sloupců v Dashboardu. Archivované sessions jsou skryté, zapneš je v Nastavení.",
                          systemImage: "lightbulb")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(28)
            }
            Divider()
            HStack {
                Spacer()
                Button("Začít") {
                    onboardingDone = true
                    dismissWindow(id: "onboarding")
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            }
            .padding(16)
        }
        .frame(width: 560, height: 600)
    }

    private func step<Content: View>(number: Int, title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("\(number). \(title)", systemImage: symbol).font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}
