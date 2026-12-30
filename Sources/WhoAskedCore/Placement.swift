import CoreGraphics

public enum Placement {
    /// From macOS 27, a dialog's window has an invisible margin (measured at about 75 points) for its shadow.
    /// Trims a little less than that, so the result still surrounds everything you can see and click.
    public static func visiblePart(of window: CGRect, hasMargin: Bool) -> CGRect {
        hasMargin && window.width > 380 && window.height > 240 ? window.insetBy(dx: 60, dy: 60) : window
    }

    /// Where to put a window of `size` beside `dialog` without covering it. All values share one
    /// coordinate space. Tries right, left, below, above.
    public static func frame(size: CGSize, beside dialog: CGRect, in screen: CGRect, gap: CGFloat = 12) -> CGRect {
        let y = min(max(dialog.midY - size.height / 2, screen.minY), max(screen.minY, screen.maxY - size.height))
        let x = min(max(dialog.midX - size.width / 2, screen.minX), max(screen.minX, screen.maxX - size.width))
        let options = [
            CGRect(origin: CGPoint(x: dialog.maxX + gap, y: y), size: size),
            CGRect(origin: CGPoint(x: dialog.minX - gap - size.width, y: y), size: size),
            CGRect(origin: CGPoint(x: x, y: dialog.minY - gap - size.height), size: size),
            CGRect(origin: CGPoint(x: x, y: dialog.maxY + gap), size: size),
        ]
        if let fit = options.first(where: { screen.contains($0) }) { return fit }
        // Nothing fits fully. Running off the screen edge is better than hiding Allow / Don't Allow.
        return options[0]
    }
}
