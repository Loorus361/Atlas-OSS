import SwiftUI

struct WorkspaceAreaSwitcher: View {
    let expanded: Bool
    let area: WorkspaceArea
    let selectArea: (WorkspaceArea) -> Void
    @State private var showingAreas = false

    var body: some View {
        Button {
            showingAreas.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: area.symbol)
                    .font(.system(size: 19))
                    .frame(width: 36, height: 36)
                    .background(Palette.blue.opacity(0.08), in: .circle)
                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(area.rawValue).font(.system(size: 12, weight: .semibold))
                        Text("Bereich wechseln").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(Palette.blue)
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
                                .font(.system(size: 23))
                                .frame(height: 28)
                            Text(item.rawValue).font(.system(size: 12, weight: .medium))
                        }
                        .frame(width: 72, height: 76)
                        .foregroundStyle(area == item ? Palette.blue : Palette.ink)
                        .background(area == item ? Palette.blue.opacity(0.10) : .clear,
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
