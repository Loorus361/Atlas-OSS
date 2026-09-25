import SwiftUI

/// Area selection at the bottom of the sidebar; opens beside it with symbols and names.
struct WorkspaceAreaSwitcher: View {
    let area: WorkspaceArea
    let selectArea: (WorkspaceArea) -> Void
    var compact = false
    @State private var showingAreas = false

    var body: some View {
        Button {
            showingAreas.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: area.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.blue)
                    .frame(width: 30, height: 30)
                    .background(Palette.blue.opacity(0.12), in: .circle)
                if !compact {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(area.rawValue).font(.callout.weight(.semibold))
                        Text("Bereich wechseln").font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .padding(compact ? 0 : 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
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
