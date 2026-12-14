import SwiftUI

/// The detail page opened from the library's top item. The top item already
/// spans the screen's width, so instead of zooming, the page grows out of it
/// in place: its cover starts as the top item's image, same place and size;
/// the bottom edge runs down to the bottom of the screen, and the sheet rises
/// out of the top item's lower edge. Closing (back, or pulling the page down)
/// plays the same motion backwards into the top item.
struct HeroDetailReveal: View {
    let item: LinkItem
    /// The top item's frame on screen.
    let origin: CGRect
    /// Bumped by the presenter to close the page from outside.
    var closeSignal = 0
    /// Called once the page has folded back; the presenter removes it then.
    var onDismissed: () -> Void
    /// 0 while the page is the size of the top item, 1 once it fills the screen.
    @State private var progress: CGFloat = 0
    /// Live pull-down distance from the page.
    @State private var pull: CGFloat = 0
    @State private var closing = false

    /// How far a pull-down folds the page back toward the top item.
    private static let pullRange: CGFloat = 520

    var body: some View {
        // A pull follows the finger part of the way back toward the top item.
        let shown = progress * (1 - min(pull / Self.pullRange, 1) * 0.6)
        DetailSheet(item: item, origin: origin, originRadius: 0, onClose: close, pull: $pull, reveal: shown)
            .background {
                // The page's own ground. Over the top item it comes in with
                // the cover, so the top item's text fades out under the same
                // image; below the top item it is opaque from the start, so
                // the cards there never show through the growing page.
                VStack(spacing: 0) {
                    Color(uiColor: .systemBackground)
                        .opacity(min(max(shown / 0.3, 0), 1))
                        .frame(height: max(origin.maxY, 0))
                    Color(uiColor: .systemBackground)
                }
                .ignoresSafeArea()
            }
            // Everything below the growing bottom edge is still the library.
            .mask {
                GeometryReader { screen in
                    // `origin` is in screen space; the mask may not start at
                    // the top of the screen, so measure from where it does.
                    let frame = screen.frame(in: .global)
                    let full = frame.height
                    let top = min(max(origin.maxY - frame.minY, 0), full)
                    let radius = 28 * (1 - shown)
                    UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
                        .frame(height: top + (full - top) * shown)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .offset(y: -min(frame.minY, 0))
                }
                .ignoresSafeArea()
            }
            .presentationBackground(.clear)
            .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.08)) { progress = 1 } }
            .onChange(of: closeSignal) { close() }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(.spring(duration: 0.42, bounce: 0)) {
            progress = 0
            pull = 0
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { onDismissed() }
        }
    }
}
