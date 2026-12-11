import SwiftUI

@main
struct ClaudeOverviewApp: App {
    @StateObject private var store: Store
    @StateObject private var board = Board()
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true

    init() {
        if CommandLine.arguments.contains("--dump") {
            Scanner.dump()
            exit(0)
        }
        for (flag, action) in [("--install-hooks", HooksInstaller.install), ("--uninstall-hooks", HooksInstaller.uninstall)]
        where CommandLine.arguments.contains(flag) {
            // Instalace a odebrání hooks i z příkazové řádky (stejně jako v Nastavení).
            do { try action(); print("Hotovo.") } catch { print("Chyba: \(error.localizedDescription)") }
            exit(0)
        }
        if CommandLine.arguments.contains("--check-question") {
            // Ladění: přečte odpověď ze stdin a vypíše nalezenou otázku.
            let text = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) ?? ""
            print(Scanner.question(in: text) ?? "(žádná otázka)")
            exit(0)
        }
        let store = Store()
        if let i = CommandLine.arguments.firstIndex(of: "--render-menubar"), i + 1 < CommandLine.arguments.count {
            // Ladicí výstup: vykreslí obsah menu baru do PNG a skončí.
            store.projects = Scanner.buildProjects()
            let r = ImageRenderer(content: MenuBarView().environmentObject(store).background(Color(nsColor: .windowBackgroundColor)))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            }
            exit(0)
        }
        _store = StateObject(wrappedValue: store)
    }

    var body: some Scene {
        Window("Claude Code · Přehled", id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(board)
                .frame(minWidth: 1000, minHeight: 680)
        }
        // Kompaktní panel: s velkým panelem SwiftUI posune obsah detailu o ~14 bodů dolů,
        // aniž by ho zmenšil, a spodek okna (připnutá časová osa) se ořízne.
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutMenuButton() }
        }
        WindowGroup("Instrukce", for: URL.self) { $url in
            if let url = url { InstructionViewer(url: url) }
        }
        .defaultSize(width: 820, height: 820)
        Window("O aplikaci Claude Overview", id: "about") {
            AboutView().frame(width: 480, height: 600)
        }
        .windowResizability(.contentSize)
        Settings {
            SettingsView().environmentObject(store)
        }
        Window("Vítej v Claude Overview", id: "onboarding") {
            OnboardingView().environmentObject(store)
        }
        .windowResizability(.contentSize)
        MenuBarExtra(isInserted: $showInMenuBar) {
            MenuBarView().environmentObject(store)
        } label: {
            if store.waitingCount > 0 {
                Label("\(store.waitingCount)", systemImage: "bubble.left.fill").labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "square.grid.2x2")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
