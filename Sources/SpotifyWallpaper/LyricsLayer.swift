import AppKit
import QuartzCore

/// A scrolling column of synced lyrics in the style of Spotify's lyrics view: the line
/// being sung is bright and full-size, the others are dimmed and slightly smaller, and
/// each line change glides the column up on a spring, every line trailing the one above
/// it by a few milliseconds.
final class LyricsLayer: CALayer {
    enum Alignment { case left, right }

    private var lines: [LyricLine] = []
    private var textLayers: [CATextLayer] = []
    /// Each line's height and its top offset from the first line, in points.
    private var lineHeights: [CGFloat] = []
    private var lineTops: [CGFloat] = []
    private(set) var activeIndex: Int?
    private(set) var trackID: String?

    private var fontSize: CGFloat = 28
    private var alignment = Alignment.left
    private var laidOutSize = CGSize.zero
    private let edgeFade = CAGradientLayer()

    /// Where the active line's center sits, as a fraction of the height from the top.
    private let anchorFraction: CGFloat = 0.40

    override init() {
        super.init()
        masksToBounds = true
        edgeFade.colors = [
            NSColor.clear.cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.clear.cgColor,
        ]
        edgeFade.locations = [0, 0.12, 0.86, 1]
        edgeFade.startPoint = CGPoint(x: 0.5, y: 1)
        edgeFade.endPoint = CGPoint(x: 0.5, y: 0)
        mask = edgeFade
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var hasLyrics: Bool { !lines.isEmpty }

    // MARK: - Content

    func setLyrics(_ lyrics: Lyrics?) {
        textLayers.forEach { $0.removeFromSuperlayer() }
        textLayers = []
        lines = lyrics?.lines ?? []
        trackID = lyrics?.trackID
        activeIndex = nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for line in lines {
            let text = CATextLayer()
            text.string = line.text.isEmpty ? "♪" : line.text
            text.isWrapped = true
            text.truncationMode = .none
            text.foregroundColor = NSColor.white.cgColor
            text.shadowColor = NSColor.black.cgColor
            text.shadowOpacity = 0.30
            text.shadowRadius = 6
            text.shadowOffset = CGSize(width: 0, height: -1)
            addSublayer(text)
            textLayers.append(text)
        }
        CATransaction.commit()
        laidOutSize = .zero
        relayout()

        guard !lines.isEmpty else { return }
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0
        fadeIn.toValue = 1
        fadeIn.duration = 0.6
        fadeIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
        add(fadeIn, forKey: "lyrics-fade-in")
    }

    func configure(fontSize: CGFloat, alignment: Alignment) {
        guard fontSize != self.fontSize || alignment != self.alignment else { return }
        self.fontSize = fontSize
        self.alignment = alignment
        laidOutSize = .zero
        relayout()
    }

    // MARK: - Layout

    /// Re-measures every line for the current width and font. Called when the frame,
    /// font, or alignment changes; never animated.
    func relayout() {
        edgeFade.frame = bounds
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size

        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let width = bounds.width
        let gap = fontSize * 0.55
        var top: CGFloat = 0
        lineHeights = []
        lineTops = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for text in textLayers {
            let string = (text.string as? String) ?? ""
            let measured = (string as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font])
            let height = ceil(measured.height) + 2
            text.font = font
            text.fontSize = fontSize
            text.contentsScale = contentsScale
            text.alignmentMode = alignment == .left ? .left : .right
            // Scale around the reading edge so dimmed lines shrink toward it.
            text.anchorPoint = CGPoint(x: alignment == .left ? 0 : 1, y: 0.5)
            text.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            lineHeights.append(height)
            lineTops.append(top)
            top += height + gap
        }
        CATransaction.commit()
        applyState(animated: false)
    }

    // MARK: - Playback

    /// Moves the highlight to `index` (nil before the first line).
    func setActiveIndex(_ index: Int?, animated: Bool) {
        guard index != activeIndex else { return }
        let previous = activeIndex
        activeIndex = index
        // Seeks and resumed playback jump; only a normal advance glides.
        let isAdvance = previous.map { index == $0 + 1 } ?? (index == 0)
        applyState(animated: animated && isAdvance)
    }

    private func applyState(animated: Bool) {
        guard textLayers.count == lineTops.count, !textLayers.isEmpty else { return }
        let focus = max(activeIndex ?? 0, 0)
        let anchorY = bounds.height * (1 - anchorFraction)   // layer is y-up
        let focusCenter = lineTops[focus] + lineHeights[focus] / 2
        let x = alignment == .left ? 0 : bounds.width
        let now = CACurrentMediaTime()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, text) in textLayers.enumerated() {
            let center = lineTops[index] + lineHeights[index] / 2
            let target = CGPoint(x: x, y: anchorY - (center - focusCenter))
            let style = Self.style(for: index, active: activeIndex)

            let fromPosition = (text.presentation() ?? text).position
            let fromOpacity = (text.presentation() ?? text).opacity
            let fromTransform = (text.presentation() ?? text).transform
            text.position = target
            text.opacity = style.opacity
            text.transform = CATransform3DMakeScale(style.scale, style.scale, 1)

            // Off-screen lines just jump; there is nothing to see.
            let visible = abs(target.y - anchorY) < bounds.height ||
                abs(fromPosition.y - anchorY) < bounds.height
            guard animated, visible else {
                text.removeAllAnimations()
                continue
            }

            // Lines below the new active one trail slightly, like a ripple.
            let delay = Double(max(0, min(index - focus + 1, 8))) * 0.035
            let spring = CASpringAnimation(keyPath: "position")
            spring.fromValue = NSValue(point: fromPosition)
            spring.toValue = NSValue(point: target)
            spring.mass = 1
            spring.stiffness = 140
            spring.damping = 20
            spring.duration = spring.settlingDuration
            spring.beginTime = now + delay
            spring.fillMode = .backwards
            text.add(spring, forKey: "lyric-position")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromOpacity
            fade.toValue = style.opacity
            fade.duration = 0.45
            fade.beginTime = now + delay
            fade.fillMode = .backwards
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            text.add(fade, forKey: "lyric-opacity")

            let grow = CASpringAnimation(keyPath: "transform")
            grow.fromValue = NSValue(caTransform3D: fromTransform)
            grow.toValue = NSValue(caTransform3D: text.transform)
            grow.mass = 1
            grow.stiffness = 160
            grow.damping = 18
            grow.duration = grow.settlingDuration
            grow.beginTime = now + delay
            grow.fillMode = .backwards
            text.add(grow, forKey: "lyric-scale")
        }
        CATransaction.commit()
    }

    private static func style(for index: Int, active: Int?) -> (opacity: Float, scale: CGFloat) {
        guard let active else { return (0.45, 0.94) }        // intro: all upcoming
        if index == active { return (1.0, 1.0) }
        if index < active { return (0.30, 0.94) }            // already sung
        return (0.45, 0.94)                                  // still to come
    }
}
