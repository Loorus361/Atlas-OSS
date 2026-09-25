import SwiftUI

/// Area selection at the bottom of the sidebar; opens beside it with symbols and names.
struct WorkspaceAreaSwitcher: View {
    let area: WorkspaceArea
    let selectArea: (WorkspaceArea) -> Void
    var compact = false
    @State private var showingAreas = false
    @State private var hovering = false

    var body: some View {
        Button {
            showingAreas.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: area.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.blue)
                    .frame(width: compact ? 36 : 20, height: compact ? 32 : 20)
                if !compact {
                    Text(area.rawValue)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, compact ? 0 : 10)
            .frame(height: compact ? 32 : 28)
            .background(hovering || showingAreas ? Palette.ink.opacity(0.08) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Bereich wechseln, aktuell \(area.rawValue)")
        .help("Bereich wechseln")
        .popover(isPresented: $showingAreas, arrowEdge: .trailing) {
            HStack(spacing: 8) {
                ForEach(WorkspaceArea.allCases) { item in
                    Button {
                        showingAreas = false
                        selectArea(item)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 22))
                                .frame(height: 28)
                            Text(item.rawValue).font(.callout.weight(.medium))
                        }
                        .frame(width: 76, height: 76)
                        .foregroundStyle(area == item ? Palette.blue : Palette.ink)
                        .background(area == item ? Palette.blue.opacity(0.14) : .clear,
                                    in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(area == item ? .isSelected : [])
                }
            }
            .padding(12)
        }
    }
}
