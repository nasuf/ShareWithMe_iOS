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
    @State private var clock = RevealClock()

    /// How far a pull-down folds the page back toward the top item.
    private static let pullRange: CGFloat = 520

    /// How far the page is shown: the transition, less the live pull, which
    /// follows the finger part of the way back toward the top item.
    private var shown: CGFloat { progress * (1 - min(pull / Self.pullRange, 1) * 0.6) }

    var body: some View {
        let shown = shown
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
            .onAppear {
                clock.run(from: 0, to: 1, spring: Spring(duration: 0.5, bounce: 0.08)) { progress = $0 }
            }
            .onDisappear { clock.stop() }
            .onChange(of: closeSignal) { close() }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        // Fold the pull into the transition without moving anything, so the
        // close carries on from exactly where the finger left the page.
        let current = shown
        progress = current
        pull = 0
        clock.run(from: current, to: 0, spring: Spring(duration: 0.42, bounce: 0)) { progress = $0 } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { onDismissed() }
        }
    }
}

/// Runs a spring frame by frame and hands each value over unanimated.
///
/// With an implicit animation, SwiftUI interpolates the cover and the mask
/// itself on every frame, while the page's scroll view (a UIKit view) is
/// laid out on its own schedule and lags a frame or two behind, so the
/// sheet's top edge stutters against the image. Setting the progress anew
/// on every frame lays out the whole page from the same value each time,
/// the way a pull under the finger already does.
@MainActor
final class RevealClock: NSObject {
    private var link: CADisplayLink?
    private var start: CFTimeInterval?
    private var from: CGFloat = 0
    private var to: CGFloat = 0
    private var spring = Spring()
    private var onFrame: ((CGFloat) -> Void)?
    private var completion: (() -> Void)?

    func run(
        from: CGFloat,
        to: CGFloat,
        spring: Spring,
        onFrame: @escaping (CGFloat) -> Void,
        completion: (() -> Void)? = nil
    ) {
        stop()
        self.from = from
        self.to = to
        self.spring = spring
        self.onFrame = onFrame
        self.completion = completion
        start = nil
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        onFrame = nil
        completion = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let start = start ?? link.timestamp
        self.start = start
        // Where the spring will be when this frame reaches the screen.
        let time = link.targetTimestamp - start
        var value = spring.value(fromValue: from, toValue: to, initialVelocity: 0, time: time)
        let settled = time >= spring.settlingDuration
            || (time >= spring.duration && abs(value - to) < 0.001)
        if settled { value = to }
        onFrame?(value)
        if settled {
            let completion = completion
            stop()
            completion?()
        }
    }
}
