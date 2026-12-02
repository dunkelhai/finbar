import AppKit
import FinbarCore
import QuartzCore

/// The stage on the Touch Bar: draws the current GIF frame and moves the mascot.
final class StageView: NSView {
    var onTap: (() -> Void)?

    private let sprite = CALayer()
    private var widthConstraint: NSLayoutConstraint!
    private var animation: GIFAnimation?
    private var gif: ResolvedGIF?
    private var spec: ResolvedState?
    private var facing: Facing = .right
    private var frameIndex = 0
    private var frameTime: Double = 0
    private var x: CGFloat = 60
    private var direction: CGFloat = 1
    private var targetX: CGFloat?
    private var lastTick = CACurrentMediaTime()
    private var timer: Timer?

    private static let barHeight: CGFloat = 30
    private static let glideSpeed: CGFloat = 140

    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.barHeight))
        wantsLayer = true
        layer?.masksToBounds = true
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
        sprite.contentsGravity = .resize
        sprite.contentsScale = 2
        layer?.addSublayer(sprite)

        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: width)
        widthConstraint.isActive = true

        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        tap.allowedTouchTypes = .direct
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var stageWidth: CGFloat {
        get { widthConstraint.constant }
        set { widthConstraint.constant = newValue }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: stageWidth, height: Self.barHeight) }

    @objc private func tapped() { onTap?() }

    // MARK: Showing a state

    func show(_ spec: ResolvedState, gif: ResolvedGIF, animation: GIFAnimation, pixelArt: Bool, facing: Facing) {
        self.spec = spec
        self.gif = gif
        self.animation = animation
        self.facing = facing
        frameIndex = 0
        frameTime = 0
        sprite.magnificationFilter = pixelArt ? .nearest : .linear
        sprite.minificationFilter = pixelArt ? .nearest : .trilinear

        let half = spriteSize.width / 2
        switch (spec.motion, spec.position) {
        case (.stay, .left): targetX = half + 4
        case (.stay, .center): targetX = width / 2
        case (.stay, .right): targetX = width - half - 4
        default: targetX = nil
        }
        render()
    }

    func clear() {
        animation = nil
        sprite.contents = nil
    }

    func start() {
        stop()
        lastTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Animation

    private var width: CGFloat { bounds.width > 0 ? bounds.width : stageWidth }

    private var spriteSize: CGSize {
        guard let animation, let gif else { return .zero }
        let height = Self.barHeight * CGFloat(gif.scale)
        return CGSize(width: height * animation.aspectRatio, height: height)
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.1)
        lastTick = now
        guard let animation, let spec else { return }

        if animation.frames.count > 1 {
            frameTime += dt
            while frameTime >= animation.delays[frameIndex] {
                frameTime -= animation.delays[frameIndex]
                frameIndex = (frameIndex + 1) % animation.frames.count
            }
        }

        let half = spriteSize.width / 2
        let minX = half + 2
        let maxX = max(minX, width - half - 2)
        if let target = targetX {
            let step = Self.glideSpeed * CGFloat(dt)
            if abs(target - x) <= step {
                x = target
                targetX = nil
            } else {
                direction = target > x ? 1 : -1
                x += direction * step
            }
        } else if spec.motion == .walk {
            x += direction * CGFloat(spec.speed) * CGFloat(dt)
            if x >= maxX { x = maxX; direction = -1 }
            if x <= minX { x = minX; direction = 1 }
        }
        x = min(max(x, minX), maxX)
        render()
    }

    private func render() {
        guard let animation, let gif else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = animation.frames[min(frameIndex, animation.frames.count - 1)]
        sprite.bounds = CGRect(origin: .zero, size: spriteSize)
        sprite.position = CGPoint(x: x, y: CGFloat(gif.offsetY))
        let artFacesRight = facing == .right
        let movingRight = direction > 0
        sprite.setAffineTransform(artFacesRight == movingRight ? .identity : CGAffineTransform(scaleX: -1, y: 1))
        CATransaction.commit()
    }
}
