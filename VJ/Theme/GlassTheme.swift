import SwiftUI

enum GlassPalette {
    static let vhsYellow = Color(red: 0.98, green: 0.80, blue: 0.28)
    static let phosphorGreen = Color(red: 0.30, green: 0.95, blue: 0.45)
    static let amberCRT = Color(red: 1.00, green: 0.62, blue: 0.16)
    static let cyanDeck = Color(red: 0.22, green: 0.90, blue: 0.95)
    static let recRed = Color(red: 1.00, green: 0.24, blue: 0.22)

    static func color(for style: RetroOverlayStyle) -> Color {
        switch style {
        case .vhsYellow: return vhsYellow
        case .camcorderWhite: return .white
        case .green: return phosphorGreen
        case .amber: return amberCRT
        case .cyan: return cyanDeck
        }
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var interactive: Bool = false

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: .rect(cornerRadius: cornerRadius)
                )
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color? = nil

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint).interactive(), in: .capsule)
            } else {
                content.glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    if let tint {
                        Capsule().fill(tint.opacity(0.18))
                    }
                }
            }
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
            }
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func liquidGlassCapsule(tint: Color? = nil) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint))
    }

    @ViewBuilder
    func vjTabBarMinimize() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct VJAmbientBackground: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            RadialGradient(
                colors: [GlassPalette.vhsYellow.opacity(0.14), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()
            RadialGradient(
                colors: [GlassPalette.cyanDeck.opacity(0.10), .clear],
                center: .bottomTrailing,
                startRadius: 40,
                endRadius: 460
            )
            .ignoresSafeArea()
        }
    }
}
