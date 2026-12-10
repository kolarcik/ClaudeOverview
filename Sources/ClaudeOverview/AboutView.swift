import SwiftUI

/// O aplikaci: ikona s názvem a podtitulem, verze, zásada soukromí a autor (logo KOLARCIK).
/// Vychází z okna O aplikaci v Homeki.
struct AboutView: View {
    @Environment(\.colorScheme) private var scheme

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "Verze \(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    if let icon = BundleImage.named("icon-1024") {
                        Image(nsImage: icon).resizable().frame(width: 128, height: 128)
                            .accessibilityHidden(true)
                    }
                    Text("Claude Overview").font(.title.bold())
                    Text("Přehled rozdělaných projektů a sessions v Claude Code")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                Text(version).font(.subheadline).foregroundStyle(.secondary)

                Label("Claude Overview čte jen data na tomto Macu: přepisy sessions v ~/.claude, stav gitu tvých projektů a nastavení aplikace Claude. Nic neodesílá na žádný server a do dat Claude Code nezapisuje, kromě vlastního logu událostí z hooks v ~/.claude-overview.",
                      systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: 420, alignment: .leading)

                VStack(spacing: 12) {
                    Text("Vytvořil").font(.caption).foregroundStyle(.secondary)
                    if let logo = BundleImage.named(scheme == .dark ? "creator-logo-dark" : "creator-logo") {
                        Image(nsImage: logo).resizable().scaledToFit().frame(maxWidth: 260)
                            .accessibilityLabel("KOLARCIK – Simple solutions for complex days")
                    }
                    Text("© 2026 Luděk Kolarčík").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Položka „O aplikaci Claude Overview“ v menu aplikace otevře vlastní okno místo systémového panelu.
struct AboutMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("O aplikaci Claude Overview") {
            openWindow(id: "about")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

/// Obrázky z Contents/Resources balíčku aplikace (při spuštění mimo .app chybí).
enum BundleImage {
    static func named(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }
}
