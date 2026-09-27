#if DEBUG
import SwiftUI

/// Prüfansicht (-gassi-activity-preview): Live-Activity-Inhalt in typischen Zuständen auf dunklem und hellem Grund,
/// weil der Simulator die echte Activity nicht in Bildschirmfotos zeigt. Tasten sind hier ohne Wirkung.
struct GassiActivityPreview: View {
    private let start = Date.now.addingTimeInterval(-(23 * 60 + 41))
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                card(.init(startedAt: start, isPaused: false, distanceMeters: 1840, gps: .recording, actionToken: UUID()))
                card(.init(startedAt: start, isPaused: true, distanceMeters: 1840, gps: .off, actionToken: UUID(),
                           activeClockStart: start.addingTimeInterval(5 * 60), pausedAt: .now.addingTimeInterval(-90)))
                card(.init(startedAt: start, isPaused: false, distanceMeters: nil, gps: .denied, actionToken: UUID()))
                card(.init(startedAt: start, isPaused: false, distanceMeters: 320, gps: .recording, actionToken: UUID()))
                    .environment(\.colorScheme, .light)
            }
            .padding(.horizontal, 10).padding(.top, 60)
        }
        .background(LinearGradient(colors: [.indigo, .black], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
    private func card(_ state: GassiActivityAttributes.ContentState) -> some View {
        GassiLockScreenContent(walkID: UUID(), state: state)
            .tint(.green)
            .background(.regularMaterial, in: .rect(cornerRadius: 24))
    }
}
#endif
