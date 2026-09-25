import SwiftUI

/// Area selection at the bottom of the sidebar. The current area stays in place;
/// the other areas unfold above it in the same row style (symbols only when collapsed).
struct WorkspaceAreaSwitcher: View {
    let area: WorkspaceArea
    let selectArea: (WorkspaceArea) -> Void
    var compact = false
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 2) {
            if expanded {
                ForEach(WorkspaceArea.allCases.filter { $0 != area }) { item in
                    AreaRow(area: item, compact: compact, current: false) {
                        expanded = false
                        selectArea(item)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            AreaRow(area: area, compact: compact, current: true, expanded: expanded) { expanded.toggle() }
                .accessibilityLabel("Bereich wechseln, aktuell \(area.rawValue)")
                .help("Bereich wechseln")
        }
        .animation(.snappy(duration: 0.2), value: expanded)
        .onExitCommand { expanded = false }
    }
}

private struct AreaRow: View {
    let area: WorkspaceArea
    let compact: Bool
    let current: Bool
    var expanded = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: area.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(current ? Palette.blue : Palette.muted)
                    .frame(width: compact ? 36 : 20, height: compact ? 32 : 20)
                if !compact {
                    Text(area.rawValue)
                    Spacer(minLength: 0)
                    if current {
                        Image(systemName: expanded ? "chevron.down" : "chevron.up")
                            .font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                    }
                }
            }
            .padding(.horizontal, compact ? 0 : 10)
            .frame(height: compact ? 32 : 28)
            .background(hovering || (current && expanded) ? Palette.ink.opacity(0.08) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(current ? "" : area.rawValue)
        .accessibilityLabel(area.rawValue)
    }
}
