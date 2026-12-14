import AppKit
import QuartzCore

/// A thin playback bar for the song info block: a track with its fill and, beneath it,
/// the elapsed time at one end and the time left at the other. It never animates by
/// itself; the owner moves it along with the playback clock.
final class ProgressBarLayer: CALayer {
    enum Alignment { case left, right, center }

    /// Sizes for one layout pass, in points.
    struct Metrics: Equatable {
        var barWidth: CGFloat
        var thickness: CGFloat
        var fontSize: CGFloat
        var alignment: Alignment

        var gap: CGFloat { (fontSize * 0.45).rounded() }
        var labelHeight: CGFloat { (fontSize * 1.3).rounded(.up) }
        /// The bar, the gap below it and the time labels.
        var height: CGFloat { thickness + gap + labelHeight }
    }

    private let trackLayer = CALayer()
    private let fillLayer = CALayer()
    private let elapsedLayer = CATextLayer()
    private let remainingLayer = CATextLayer()

    private var metrics = Metrics(barWidth: 200, thickness: 3, fontSize: 11, alignment: .left)
    private var laidOutSize = CGSize.zero
    /// Seconds played and the song's length (CALayer already has a `duration`).
    private(set) var played: Double = 0
    private(set) var songLength: Double = 0
    private var shownElapsed = -1
    private var shownRemaining = -1

    var hasDuration: Bool { songLength > 0 }

    override init() {
        super.init()
        trackLayer.backgroundColor = NSColor(white: 1, alpha: 0.28).cgColor
        fillLayer.backgroundColor = NSColor.white.cgColor
        addSublayer(trackLayer)
        addSublayer(fillLayer)
        for label in [elapsedLayer, remainingLayer] {
            label.foregroundColor = NSColor(white: 1, alpha: 0.65).cgColor
            label.isWrapped = false
            label.truncationMode = .none
            addSublayer(label)
        }
        elapsedLayer.alignmentMode = .left
        remainingLayer.alignmentMode = .right
        // Same soft shadow as the title and artist, so the bar reads on light covers.
        shadowColor = NSColor.black.cgColor
        shadowOpacity = 0.45
        shadowRadius = 5
        shadowOffset = CGSize(width: 0, height: -1)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Layout

    func configure(_ metrics: Metrics, scale: CGFloat) {
        let fontChanged = metrics.fontSize != self.metrics.fontSize
        guard metrics != self.metrics || bounds.size != laidOutSize ||
              contentsScale != scale else { return }
        self.metrics = metrics
        laidOutSize = bounds.size
        contentsScale = scale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let font = NSFont.monospacedDigitSystemFont(ofSize: metrics.fontSize, weight: .semibold)
        for label in [elapsedLayer, remainingLayer] {
            label.font = font
            label.fontSize = metrics.fontSize
            label.contentsScale = scale
        }
        for bar in [trackLayer, fillLayer] {
            bar.contentsScale = scale
        }
        if fontChanged { shownElapsed = -1 }   // re-render the labels in the new size

        let barX = barOrigin()
        trackLayer.frame = CGRect(
            x: barX, y: metrics.labelHeight + metrics.gap,
            width: metrics.barWidth, height: metrics.thickness)
        trackLayer.cornerRadius = metrics.thickness / 2
        let half = metrics.barWidth / 2
        elapsedLayer.frame = CGRect(
            x: barX, y: 0, width: half, height: metrics.labelHeight)
        remainingLayer.frame = CGRect(
            x: barX + half, y: 0, width: half, height: metrics.labelHeight)
        applyProgress(force: true)
    }

    private func barOrigin() -> CGFloat {
        let room = max(0, bounds.width - metrics.barWidth)
        switch metrics.alignment {
        case .left: return 0
        case .right: return room
        case .center: return room / 2
        }
    }

    // MARK: - Progress

    /// Moves the fill and updates the labels. Cheap enough to call many times a second:
    /// layers only change when something visible does.
    func setProgress(elapsed: Double, duration: Double) {
        songLength = max(0, duration)
        played = min(max(0, elapsed), songLength)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyProgress(force: false)
        CATransaction.commit()
    }

    private func applyProgress(force: Bool) {
        let fraction = songLength > 0 ? CGFloat(played / songLength) : 0
        let width = (metrics.barWidth * fraction).rounded(toPixelsOf: contentsScale)
        if force || abs(width - fillLayer.bounds.width) >= 0.25 {
            let track = trackLayer.frame
            fillLayer.frame = CGRect(
                x: track.minX, y: track.minY, width: width, height: track.height)
            fillLayer.cornerRadius = min(track.height, width) / 2
            fillLayer.isHidden = width <= 0
        }

        let wholeElapsed = Int(played)
        let wholeRemaining = max(0, Int(songLength) - wholeElapsed)
        guard force || wholeElapsed != shownElapsed || wholeRemaining != shownRemaining else {
            return
        }
        shownElapsed = wholeElapsed
        shownRemaining = wholeRemaining
        let visible = songLength > 0
        elapsedLayer.string = visible ? Self.format(wholeElapsed) : ""
        remainingLayer.string = visible ? "\u{2212}" + Self.format(wholeRemaining) : ""
    }

    /// 3:07, or 1:02:07 past an hour.
    static func format(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// A still copy in the same state, for the outgoing scene of a song change.
    func makeStillCopy() -> ProgressBarLayer {
        let copy = ProgressBarLayer()
        copy.bounds = bounds
        copy.configure(metrics, scale: contentsScale)
        copy.setProgress(elapsed: played, duration: songLength)
        return copy
    }
}

private extension CGFloat {
    /// Rounds to the nearest device pixel so the fill's end never sits between pixels.
    func rounded(toPixelsOf scale: CGFloat) -> CGFloat {
        let scale = Swift.max(scale, 1)
        return (self * scale).rounded() / scale
    }
}
