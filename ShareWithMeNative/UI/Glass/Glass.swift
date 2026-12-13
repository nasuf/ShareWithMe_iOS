import SwiftUI

/// Glass primitives.
///
/// On iOS 26+ every surface here is Apple's own Liquid Glass material
/// (`glassEffect`), so refraction, rim light, the system's transparency
/// setting and Reduce Transparency all come from the OS instead of being
/// painted by hand. A few presentation-only surfaces (a sheet backdrop that
/// hosts a Flutter-style drag handle) fall back to a tuned `.ultraThinMaterial`
/// where the glass would be hidden behind opaque content anyway.
struct GlassPanelModifier: ViewModifier {
    var shape: AnyShape
    var interactive = false
    var tint: Color?
    var fallbackFill: Color

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    tint == nil
                        ? .regular.interactive(interactive)
                        : .regular.tint(tint!).interactive(interactive),
                    in: shape
                )
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(fallbackFill, in: shape)
                .overlay {
                    shape
                        .stroke(Color.white.opacity(0.55), lineWidth: 0.75)
                        .blendMode(.plusLighter)
                }
        }
    }
}

extension View {
    /// Regular Liquid Glass in any shape.
    func liquidGlass<S: Shape>(_ shape: S, interactive: Bool = false, tint: Color? = nil, fallbackFill: Color = .white.opacity(0.72)) -> some View {
        modifier(GlassPanelModifier(shape: AnyShape(shape), interactive: interactive, tint: tint, fallbackFill: fallbackFill))
    }

    func liquidGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        liquidGlass(Capsule(style: .continuous), interactive: interactive, tint: tint)
    }

    func liquidGlassRounded(_ radius: CGFloat, interactive: Bool = false, tint: Color? = nil) -> some View {
        liquidGlass(RoundedRectangle(cornerRadius: radius, style: .continuous), interactive: interactive, tint: tint)
    }
}

/// A capsule that draws through a shrinking press, the way every control in
/// the app responds to a finger.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A round glass control: 44pt hit target, symbol centred, optional tint for
/// the active state.
struct GlassCircleButton: View {
    let symbol: String
    let accessibilityLabel: String
    var size: CGFloat = 44
    var foreground: Color?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(foreground ?? .primary)
                .frame(width: size, height: size)
                .liquidGlassCapsule(interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// The screen backdrop: a cover photo blown up and veiled, so the page takes
/// its tint from the content. Falls back to the token gradient.
struct AmbientBackdrop: View {
    let imageURL: String?
    let tokens: AppTokens
    var veil: Double = 0.6

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(colors: tokens.backdropGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                if let imageURL, let url = URL(string: imageURL) {
                    // Blurring a .fill image inside a clipped frame: the blur
                    // samples transparent edges otherwise and turns white.
                    Color.clear
                        .overlay {
                            AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.6))) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                }
                            }
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: 28)
                        .id(imageURL)
                        .transition(.opacity)
                }
                // Dark mode needs a heavy veil to keep text readable over a
                // colourful blur; light mode only a hush.
                tokens.backdropVeil.opacity(tokens.isDark ? 0.9 : veil * 0.5)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
    }
}

/// The frosted band behind pinned chrome; `progress` fades it in.
struct FrostedStrip: View {
    var progress: Double

    var body: some View {
        if progress > 0 {
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(progress)
                .ignoresSafeArea(edges: .top)
        }
    }
}