import SwiftUI

/// Shared frame for editing sheets: title, grouped native form, and a fixed action bar.
/// Return saves, Escape cancels.
struct FormSheet<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var width: CGFloat = 480
    var height: CGFloat = 420
    let validation: String?
    let primaryTitle: String
    var primaryDisabled = false
    var note: String? = nil
    let primary: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                if let subtitle { Text(subtitle).foregroundStyle(Palette.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 18)
            Form { content }
                .formStyle(.grouped)
            Divider()
            HStack(spacing: 10) {
                if let validation {
                    Label(validation, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let note {
                    Text(note).font(.callout).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(primaryTitle, action: primary).keyboardShortcut(.defaultAction).disabled(primaryDisabled)
            }
            .padding(16)
        }
        .frame(width: width, height: height)
    }
}
