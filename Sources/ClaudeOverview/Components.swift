import SwiftUI

struct StatusPill: View {
    let status: ProjectStatus
    var body: some View {
        Label {
            Text(status.label).foregroundStyle(.primary)
        } icon: {
            Image(systemName: status.symbol).foregroundStyle(status.color)
        }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(status.color.opacity(0.15), in: Capsule())
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct StageBar: View {
    let stage: Int
    let color: Color
    var showLabels = true
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                ForEach(0..<WorkStage.names.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < stage ? color : Color.secondary.opacity(0.18))
                        .frame(height: 5)
                }
            }
            if showLabels {
                HStack(spacing: 3) {
                    ForEach(0..<WorkStage.names.count, id: \.self) { i in
                        Text(WorkStage.names[i])
                            .font(.system(size: 10, weight: i == stage - 1 ? .semibold : .regular))
                            .foregroundStyle(i < stage ? .primary : .secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage > 0 ? "Fáze: \(WorkStage.names[stage - 1])" : "Fáze neznámá")
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2)))
    }
}

/// Krátké vysvětlení, proč má projekt svůj stav.
struct StatusReason: View {
    let project: Project
    var lines: Int? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "info.circle").foregroundStyle(project.status.color)
            Text(project.statusReason).lineLimit(lines).fixedSize(horizontal: false, vertical: lines == nil)
        }
        .font(.caption)
        .foregroundStyle(.primary.opacity(0.8))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: lines == nil ? nil : .infinity, alignment: .topLeading)
        .background(project.status.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
}
