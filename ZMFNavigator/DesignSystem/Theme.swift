import SwiftUI

/// ZMF visual language: deep midnight blue, black glass panels, electric-blue accents.
enum ZMFTheme {
    static let midnight = Color(red: 0.031, green: 0.071, blue: 0.180)
    static let deepSpace = Color(red: 0.012, green: 0.024, blue: 0.071)
    static let electric = Color(red: 0.118, green: 0.690, blue: 1.0)
    static let electricSoft = Color(red: 0.47, green: 0.84, blue: 1.0)
    static let panel = Color.black.opacity(0.45)
    static let stroke = Color.white.opacity(0.12)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.2)
    static let danger = Color(red: 1.0, green: 0.33, blue: 0.36)
    static let success = Color(red: 0.3, green: 0.9, blue: 0.6)

    static var background: LinearGradient {
        LinearGradient(colors: [deepSpace, midnight, Color(red: 0.05, green: 0.10, blue: 0.26)],
                       startPoint: .top, endPoint: .bottom)
    }

    static let spring = Animation.spring(response: 0.45, dampingFraction: 0.82)
}

struct ZMFBackground: View {
    var body: some View {
        ZStack {
            ZMFTheme.background
            RadialGradient(colors: [ZMFTheme.electric.opacity(0.18), .clear], center: .topTrailing, startRadius: 10, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

struct GlassPanel: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(ZMFTheme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(ZMFTheme.stroke, lineWidth: 1))
    }
}

extension View {
    func glassPanel(padding: CGFloat = 16) -> some View { modifier(GlassPanel(padding: padding)) }

    /// Standard screen chrome: gradient background and dark styling.
    func zmfScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(ZMFBackground())
            .tint(ZMFTheme.electric)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let symbol { Image(systemName: symbol).foregroundStyle(ZMFTheme.electric) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(.white)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.6)) }
            }
            Spacer()
        }
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = ZMFTheme.electric
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 1))
            .foregroundStyle(color)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = ZMFTheme.electric
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(color.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.black)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(ZMFTheme.spring, value: configuration.isPressed)
    }
}

/// Animated audio waveform. Respects Reduce Motion.
struct WaveformView: View {
    var isActive: Bool
    var bars: Int = 24
    var color: Color = ZMFTheme.electric
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isActive || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let phase = Double(i) * 0.55
                    let h = isActive && !reduceMotion ? 0.25 + 0.75 * abs(sin(t * 3.1 + phase) * cos(t * 1.7 + phase * 0.5)) : 0.2
                    Capsule().fill(color.gradient).frame(width: 3).frame(height: max(3, 28 * h))
                }
            }
            .frame(height: 30)
        }
        .accessibilityHidden(true)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(ZMFTheme.electric)
            Text(title).font(.headline).foregroundStyle(.white)
            Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}

/// Banner used whenever a feature depends on something that is unavailable.
struct NoticeBanner: View {
    let symbol: String
    let text: String
    var color: Color = ZMFTheme.warning
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.footnote).foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
