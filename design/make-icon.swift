// Vykreslí ikonu Claude Overview (1024 × 1024) ve stylu ikony Homeki:
// zaoblený čtverec s gradientem, průsvitně bílý glyf, barevné zvýraznění.
// Motiv: mřížka 2 × 2 karet projektů, každá s tečkou stavu a pruhem fáze.
// Spuštění: swift design/make-icon.swift <výstup.png>
import SwiftUI
import AppKit

struct Tile: View {
    let dot: Color
    let fill: CGFloat   // jak daleko je pruh fáze
    var body: some View {
        RoundedRectangle(cornerRadius: 58, style: .continuous)
            .fill(LinearGradient(colors: [.white.opacity(0.96), .white.opacity(0.74)], startPoint: .top, endPoint: .bottom))
            .frame(width: 282, height: 282)
            .overlay(alignment: .topLeading) {
                Circle().fill(dot).frame(width: 72, height: 72).offset(x: 40, y: 40)
            }
            .overlay(alignment: .bottomLeading) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(red: 0.23, green: 0.20, blue: 0.62).opacity(0.22)).frame(width: 200, height: 34)
                    Capsule().fill(Color(red: 0.27, green: 0.22, blue: 0.75)).frame(width: 200 * fill, height: 34)
                }
                .offset(x: 40, y: -44)
            }
    }
}

struct Icon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 228, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.46, green: 0.40, blue: 0.95), Color(red: 0.24, green: 0.19, blue: 0.70)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 1024, height: 1024)
            .overlay {
                VStack(spacing: 48) {
                    HStack(spacing: 48) {
                        Tile(dot: Color(red: 0.96, green: 0.56, blue: 0.10), fill: 0.35)
                        Tile(dot: Color(red: 0.20, green: 0.55, blue: 1.00), fill: 0.6)
                    }
                    HStack(spacing: 48) {
                        Tile(dot: Color(red: 0.20, green: 0.72, blue: 0.40), fill: 1.0)
                        Tile(dot: Color(red: 0.62, green: 0.64, blue: 0.70), fill: 0.8)
                    }
                }
            }
    }
}

@MainActor func render(to path: String) {
    // macOS ikona má kolem těla průhledný okraj (tělo 824 px z 1024) a jemný stín, jako ikona Homeki.
    let content = Icon()
        .compositingGroup()
        .scaleEffect(824.0 / 1024.0)
        .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
        .frame(width: 1024, height: 1024)
    let r = ImageRenderer(content: content)
    r.scale = 1
    guard let cg = r.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("ok")
}
MainActor.assumeIsolated { render(to: CommandLine.arguments[1]) }
