import SwiftUI

/// The detail page opened from the library's top item. The top item already
/// spans the screen's width, so rather than zooming, the page grows out of it
/// in place: the image stays where it is and the bottom edge runs down to the
/// bottom of the screen. Closing (back, or pulling the page down) rolls the
/// bottom edge back up into the top item.
struct HeroDetailReveal: View {
    let item: LinkItem
    /// The top item's frame on screen.
    let origin: CGRect
    /// Bumped by the presenter to close the page from outside.
    var closeSignal = 0
    /// Called once the page has rolled back up; the presenter removes it then.
    var onDismissed: () -> Void
    /// 0 while the page is the size of the top item, 1 once it fills the screen.
    @State private var progress: CGFloat = 0
    /// Live pull-down distance from the page.
    @State private var pull: CGFloat = 0
    @State private var closing = false

    /// How far a pull-down rolls the page back toward the top item.
    private static let pullRange: CGFloat = 420

    var body: some View {
        let shown = progress * (1 - min(pull / Self.pullRange, 1) * 0.7)
        DetailSheet(item: item, origin: origin, originRadius: 0, onClose: close, pull: $pull)
            // The cover's own background is clear so the library stays
            // visible around the growing page; the page brings its own.
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            // The page's own content fades in over the top item's, which it
            // covers at the start, and fades out again on the way back.
            .opacity(min(progress / 0.45, 1))
            .mask {
                GeometryReader { screen in
                    let top = min(max(origin.maxY, 0), screen.size.height)
                    let bottom = top + (screen.size.height - top) * shown
                    // The same soft lower edge the top item fades out with.
                    let fade = origin.height * 0.2 * (1 - shown)
                    VStack(spacing: 0) {
                        Rectangle().frame(height: max(bottom - fade, 0))
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: fade)
                        Spacer(minLength: 0)
                    }
                }
                .ignoresSafeArea()
            }
            .presentationBackground(.clear)
            .onAppear { withAnimation(.smooth(duration: 0.42)) { progress = 1 } }
            .onChange(of: closeSignal) { close() }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(.smooth(duration: 0.36)) {
            progress = 0
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { onDismissed() }
        }
    }
}
