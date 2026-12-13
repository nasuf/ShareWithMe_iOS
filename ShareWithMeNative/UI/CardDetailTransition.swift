import SwiftUI

/// The detail page opened from a card: it grows out of the card's own frame
/// and corner radius into a full-screen page, and closing shrinks it back to
/// the very same spot instead of sliding away.
///
/// A full-screen cover with a clear background keeps the library visible
/// around the shrinking page. The page always lays out at full-screen size;
/// only the window it is seen through opens from the card's frame to the
/// whole screen as `growth` goes from 0 to 1. The pull-down in `DetailSheet`
/// drives the same `growth` value, so the gesture and the transition move
/// along one path.
struct CardDetailCover: ViewModifier {
    @Binding var request: OpenDetailRequest?
    @State private var growth: CGFloat = 0
    @State private var closing = false

    /// Debug-only slow motion (`-transitionSlowMo 5`) so the transition can
    /// be sampled frame by frame from the command line.
    private static var slowMo: Double {
        #if DEBUG
        let value = UserDefaults.standard.double(forKey: "transitionSlowMo")
        return value > 0 ? value : 1
        #else
        return 1
        #endif
    }

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $request, onDismiss: { request = nil }) { request in
                GeometryReader { proxy in
                    let screen = proxy.size
                    let origin = request.origin
                    DetailSheet(
                        item: request.item,
                        origin: origin,
                        originRadius: request.originRadius,
                        onClose: close,
                        pull: origin == nil ? nil : Binding(
                            get: { (1 - growth) * DetailSheet.pullDistance },
                            set: { pull in
                                // The close animation owns growth once it starts.
                                guard !closing else { return }
                                growth = 1 - min(max(pull / DetailSheet.pullDistance, 0), 1)
                            }
                        )
                    )
                    .cardWindow(origin: origin, radius: request.originRadius, growth: origin == nil ? 1 : growth, screen: screen)
                }
                // The card's frame is measured in global (screen) coordinates,
                // so the window must be measured against the whole screen too.
                .ignoresSafeArea()
                .presentationBackground(.clear)
                .onAppear {
                    guard request.origin != nil else { return }
                    growth = 0
                    withAnimation(.spring(response: 0.46 * Self.slowMo, dampingFraction: 0.9)) { growth = 1 }
                    #if DEBUG
                    // `-closeDetailAfter <seconds>` exercises the shrink-back
                    // path from the command line.
                    let after = UserDefaults.standard.double(forKey: "closeDetailAfter")
                    if after > 0 {
                        Task {
                            try? await Task.sleep(for: .seconds(after))
                            print("closeDetailAfter: closing at", Date().timeIntervalSince1970)
                            close()
                        }
                    }
                    #endif
                }
            }
    }

    private func close() {
        guard !closing else { return }
        guard request?.origin != nil else {
            request = nil
            return
        }
        closing = true
        withAnimation(.spring(response: 0.38 * Self.slowMo, dampingFraction: 0.92)) {
            growth = 0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(Int(330 * Self.slowMo)))
            // The page has already shrunk into the card; skip the cover's own
            // slide-down so it doesn't play a second exit.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { request = nil }
            closing = false
        }
    }
}

extension View {
    func cardDetailCover(_ request: Binding<OpenDetailRequest?>) -> some View {
        modifier(CardDetailCover(request: request))
    }

    /// A window that opens from the card's frame to the whole screen while
    /// `growth` goes from 0 to 1; the content inside is never resized.
    func cardWindow(origin: CGRect?, radius: CGFloat, growth: CGFloat, screen: CGSize) -> some View {
        modifier(CardWindow(origin: origin, radius: radius, growth: growth, screen: screen))
    }
}

struct CardWindow: ViewModifier {
    var origin: CGRect?
    var radius: CGFloat
    var growth: CGFloat
    var screen: CGSize

    func body(content: Content) -> some View {
        guard let origin, origin.width > 1, screen.width > 1 else {
            return AnyView(content)
        }
        let p = min(max(growth, 0), 1)
        let w = origin.width + (screen.width - origin.width) * p
        let h = origin.height + (screen.height - origin.height) * p
        let x = origin.minX * (1 - p)
        let y = origin.minY * (1 - p)
        let corner = radius + (28 - radius) * p
        return AnyView(
            content
                // Lay out once at full size, then show only the top-left
                // w × h of it, so the cover image leads the growing window.
                .frame(width: screen.width, height: screen.height)
                .frame(width: w, height: h, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(.white.opacity(0.3 * (1 - p)), lineWidth: 0.75)
                }
                .offset(x: x, y: y)
                .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        )
    }
}
