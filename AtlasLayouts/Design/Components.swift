import SwiftUI

struct Surface<Content: View>: View {
    var color: Color = Palette.surface
    var padding: CGFloat = 22
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(color, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.line) }
    }
}

/// Scrollable page body with a readable maximum width, shared by all workspace pages.
struct PageScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: 1000, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Palette.canvas)
    }
}
