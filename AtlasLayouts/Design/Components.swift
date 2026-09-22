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

struct RosieIdentity: View {
    var color: Color = Palette.blue
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "dog.fill").font(.system(size: 23))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.09), in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                Text("Rosie").font(.system(size: 15, weight: .semibold))
                Text("Unser Alltag, an einem Ort.").font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
        }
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

struct KindIcon: View {
    let kind: DemoKind
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(kind.color)
            .frame(width: size, height: size)
            .background(kind.color.opacity(0.09), in: .rect(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

struct MetricTile: View {
    let kind: DemoKind
    let value: String
    let caption: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Surface(padding: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(kind.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                        Text(value).font(.system(size: 27, weight: .semibold)).monospacedDigit()
                        Text(caption).font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 4)
                    KindIcon(kind: kind)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct EventRow: View {
    let event: DemoEvent
    var roomy = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Text(event.time).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.muted).frame(width: 42, alignment: .leading)
                KindIcon(kind: event.kind, size: roomy ? 44 : 34)
                VStack(alignment: .leading, spacing: 6) {
                    Text(event.title).font(.system(size: roomy ? 15 : 12, weight: .medium))
                    Text(event.subtitle).font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .padding(.vertical, roomy ? 17 : 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct FoodProgress: View {
    let consumed: Int
    let target: Int
    var color: Color = Palette.orange
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(consumed)").font(.system(size: 31, weight: .semibold)).monospacedDigit()
                Text("/ \(target) kcal").font(.system(size: 13)).foregroundStyle(Palette.muted)
                Spacer()
            }
            ProgressView(value: Double(min(consumed, target)), total: Double(target)).tint(color)
            Text(consumed <= target ? "Noch \(target - consumed) kcal im Beispielplan" : "\(consumed - target) kcal über dem Beispielplan")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
    }
}

struct ActionButton: View {
    let title: String
    var symbol = "plus"
    var color: Color = Palette.blue
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 17).padding(.vertical, 11)
                .foregroundStyle(.white)
                .background(color, in: .rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}

struct InsurancePreview: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    KindIcon(kind: .insurance)
                    Spacer()
                    Text("IN PRÜFUNG").font(.system(size: 9, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Palette.purple)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(Palette.purple.opacity(0.08), in: .capsule)
                }
                Text("Eine Einreichung ist offen.").font(.system(size: 15, weight: .semibold))
                Text("Kontrolltermin vom 18. September").font(.system(size: 11)).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline) {
                    Text("168,00 €").font(.system(size: 25, weight: .medium)).monospacedDigit()
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(Palette.purple)
                }
                Text("Eingereichter Betrag · noch keine Entscheidung").font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct DemoRoute: View {
    var color: Color = Palette.green
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(color.opacity(0.055))
                Path { path in
                    for fraction in [0.2, 0.5, 0.8] {
                        path.move(to: CGPoint(x: 0, y: h * fraction))
                        path.addLine(to: CGPoint(x: w, y: h * (fraction + 0.08)))
                        path.move(to: CGPoint(x: w * fraction, y: 0))
                        path.addLine(to: CGPoint(x: w * (fraction - 0.1), y: h))
                    }
                }.stroke(color.opacity(0.09), lineWidth: 9)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.2, y: h * 0.72))
                    p.addCurve(to: CGPoint(x: w * 0.72, y: h * 0.28), control1: CGPoint(x: w * 0.1, y: -h * 0.08), control2: CGPoint(x: w * 0.5, y: h * 0.55))
                    p.addCurve(to: CGPoint(x: w * 0.8, y: h * 0.7), control1: CGPoint(x: w * 0.97, y: h * 0.03), control2: CGPoint(x: w * 0.98, y: h * 0.63))
                    p.addCurve(to: CGPoint(x: w * 0.2, y: h * 0.72), control1: CGPoint(x: w * 0.58, y: h * 0.98), control2: CGPoint(x: w * 0.47, y: h * 0.57))
                }.stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                Circle().fill(color).frame(width: 12, height: 12)
                    .overlay { Circle().stroke(.white, lineWidth: 3) }
                    .position(x: w * 0.2, y: h * 0.72)
            }
        }
        .accessibilityLabel("Schematische Beispielroute, keine echte Karte")
    }
}

struct CategoryLinks: View {
    let session: DemoSession
    var body: some View {
        HStack(spacing: 23) {
            ForEach(DemoKind.allCases) { kind in
                Button { session.sheet = .detail(kind) } label: {
                    Label(kind.rawValue, systemImage: kind.symbol).font(.system(size: 12, weight: .medium))
                }.buttonStyle(.plain)
            }
        }
    }
}
