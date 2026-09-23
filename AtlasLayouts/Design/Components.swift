import SwiftUI

struct AtlasBrand: View {
    var color: Color = Palette.blue
    var compact = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.08), in: .rect(cornerRadius: 11))
            if !compact { Text("Atlas").font(.system(size: 21, weight: .semibold, design: .rounded)) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SectionHeading: View {
    let title: String
    var eyebrow: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let eyebrow {
                Text(eyebrow.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(Palette.muted)
            }
            Text(title).font(.system(size: 25, weight: .semibold))
        }
    }
}

struct Surface<Content: View>: View {
    var color: Color = .white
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
