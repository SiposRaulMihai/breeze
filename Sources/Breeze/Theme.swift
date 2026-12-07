import SwiftUI

// Design tokens. macOS 14 has no native Liquid Glass API (that's macOS 26),
// so the glass is built from system materials + a specular rim + soft depth.
enum Theme {
    static let radius: CGFloat = 24
    static let smallRadius: CGFloat = 14
    static let gap: CGFloat = 14

    static let mint = Color(red: 0.42, green: 0.86, blue: 0.74)
    static let sky = Color(red: 0.45, green: 0.70, blue: 1.00)
    static let lilac = Color(red: 0.70, green: 0.60, blue: 1.00)
    static let peach = Color(red: 1.00, green: 0.72, blue: 0.50)
    static let coral = Color(red: 1.00, green: 0.45, blue: 0.48)

    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Cool mint → sky → peach → coral as things heat up.
    static func temperature(_ c: Double?) -> Color {
        guard let c else { return .secondary }
        let stops: [(Double, NSColor)] = [
            (35, NSColor(mint)), (55, NSColor(sky)), (72, NSColor(peach)), (90, NSColor(coral)),
        ]
        if c <= stops[0].0 { return Color(stops[0].1) }
        for i in 1..<stops.count where c <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let t = CGFloat((c - a) / (b - a))
            return Color(ca.blended(withFraction: t, of: cb) ?? cb)
        }
        return Color(stops.last!.1)
    }

    static func mood(_ c: Double?) -> String {
        guard let c else { return "Warming up the sensors…" }
        switch c {
        case ..<50: return "Cool and comfy"
        case ..<70: return "Nicely warm"
        case ..<85: return "Working hard"
        default: return "Running hot"
        }
    }
}

struct Glass: ViewModifier {
    var radius: CGFloat = Theme.radius
    var padding: CGFloat = 18
    var tint: Color = .clear

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(tint.opacity(0.10))
                    shape.fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03)],
                                              startPoint: .top, endPoint: .center))
                }
                .shadow(color: .black.opacity(0.10), radius: 20, x: 0, y: 10)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.10), .white.opacity(0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
                    .blendMode(.overlay)
            }
            .clipShape(shape)
    }
}

extension View {
    func glass(radius: CGFloat = Theme.radius, padding: CGFloat = 18, tint: Color = .clear) -> some View {
        modifier(Glass(radius: radius, padding: padding, tint: tint))
    }
}

/// Soft pastel blobs behind the glass so the material has something to refract.
struct GlassBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                (scheme == .dark ? Color(red: 0.07, green: 0.08, blue: 0.12) : Color(red: 0.95, green: 0.96, blue: 0.99))
                blob(Theme.sky, w * 0.55).offset(x: -w * 0.30, y: -h * 0.30)
                blob(Theme.mint, w * 0.45).offset(x: w * 0.30, y: h * 0.30)
                blob(Theme.lilac, w * 0.40).offset(x: w * 0.35, y: -h * 0.35)
                blob(Theme.peach, w * 0.30).offset(x: -w * 0.25, y: h * 0.40)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
    }

    private func blob(_ c: Color, _ size: CGFloat) -> some View {
        Circle().fill(c.opacity(scheme == .dark ? 0.35 : 0.55)).frame(width: size, height: size).blur(radius: size * 0.28)
    }
}

/// Pill-style segmented control with a sliding glass thumb.
struct GlassSegmented<T: Hashable & Identifiable>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T) -> String
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { opt in
                let on = opt == selection
                Text(label(opt))
                    .font(.system(size: 12, weight: on ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(on ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if on {
                            Capsule().fill(.regularMaterial)
                                .overlay(Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                                .matchedGeometryEffect(id: "thumb", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { selection = opt } }
            }
        }
        .padding(3)
        .background(Capsule().fill(.primary.opacity(0.06)))
    }
}

/// Little fan that spins at a speed proportional to its RPM. The rotation is a
/// Core Animation layer animation, so it runs in the window server and costs
/// the app almost no CPU (a SwiftUI TimelineView here used ~40%).
struct SpinningFan: View {
    var rpm: Double
    var color: Color = Theme.sky
    var size: CGFloat = 46

    var body: some View {
        SpinLayer(period: rpm < 1 ? 0 : (3000 / rpm * 10).rounded() / 10, color: NSColor(color), glyph: size * 0.55)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(0.15)))
            .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 0.5))
    }
}

private struct SpinLayer: NSViewRepresentable {
    var period: Double
    var color: NSColor
    var glyph: CGFloat

    func makeNSView(context: Context) -> SpinView { SpinView() }
    func updateNSView(_ v: SpinView, context: Context) { v.configure(period: period, color: color, glyph: glyph) }

    final class SpinView: NSView {
        private let spinner = CALayer()
        private var period: Double = -1
        private var key = ""

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            spinner.contentsGravity = .center
            layer?.addSublayer(spinner)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            spinner.bounds = bounds
            spinner.position = CGPoint(x: bounds.midX, y: bounds.midY)
            spinner.contentsScale = window?.backingScaleFactor ?? 2
            CATransaction.commit()
        }

        func configure(period: Double, color: NSColor, glyph: CGFloat) {
            let k = "\(color)\(glyph)"
            if k != key {
                key = k
                let cfg = NSImage.SymbolConfiguration(pointSize: glyph, weight: .medium)
                    .applying(.init(paletteColors: [color]))
                spinner.contents = NSImage(systemSymbolName: "fanblades.fill", accessibilityDescription: "Fan")?
                    .withSymbolConfiguration(cfg)
            }
            guard period != self.period else { return }
            self.period = period
            spinner.removeAnimation(forKey: "spin")
            guard period > 0 else { return }
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = -2 * Double.pi
            a.duration = period
            a.repeatCount = .infinity
            spinner.add(a, forKey: "spin")
        }
    }
}

struct Sparkline: View {
    var values: [Double]
    var color: Color

    var body: some View {
        GeometryReader { geo in
            if values.count > 1, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 2)
                Path { p in
                    for (i, v) in values.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(values.count - 1)
                        let y = geo.size.height * (1 - CGFloat((v - lo) / span))
                        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct Chip: View {
    var symbol: String
    var title: String
    var value: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Text(title).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
            Text(value).font(Theme.number(12)).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(.white.opacity(0.12)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
    }
}
