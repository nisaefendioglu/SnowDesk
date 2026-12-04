import AppKit
import QuartzCore

/// Sağ alt köşedeki mor atkılı kardan adam.
@MainActor
final class Snowman: NSObject {
    static let size = CGSize(width: 150, height: 215)

    let body = CALayer()
    private var eyes: [CAShapeLayer] = []
    private let cap = CAShapeLayer()
    private(set) var headSnow: CGFloat = 0
    private let maxSnow: CGFloat = 9
    private var shaking = false
    private var pendingShake = false
    /// Kardan adamın sol üst köşesi, ekranın sol üst köşesine göre (kar simülasyonu koordinatları).
    var originTopLeft = CGPoint.zero
    var onShed: ((CGPoint, CGPoint, CGFloat) -> Void)?

    private let headC = CGPoint(x: 75, y: 50)   // y aşağı
    private let headR: CGFloat = 29
    private let noise: [CGFloat] = (0...24).map { _ in CGFloat.random(in: 0.8...1.15) }

    private func Y(_ y: CGFloat) -> CGFloat { Snowman.size.height - y }
    private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: Y(y)) }

    init(host: CALayer) {
        super.init()
        body.actions = noActions
        body.bounds = CGRect(origin: .zero, size: Snowman.size)
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        body.position = CGPoint(x: Snowman.size.width / 2, y: 0)
        host.addSublayer(body)
        build()
        scheduleBlink()
    }

    // MARK: - Çizim

    private func shape(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat = 1) -> CAShapeLayer {
        let s = CAShapeLayer()
        s.actions = noActions
        s.path = path
        s.fillColor = fill
        s.strokeColor = stroke
        s.lineWidth = width
        s.lineCap = .round
        s.lineJoin = .round
        return s
    }

    private func dot(_ c: CGPoint, _ r: CGFloat, _ color: CGColor) -> CAShapeLayer {
        shape(CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil), fill: color)
    }

    private func ball(_ c: CGPoint, _ r: CGFloat, _ line: CGColor) -> CALayer {
        let holder = CALayer()
        holder.actions = noActions
        holder.frame = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        let g = CAGradientLayer()
        g.type = .radial
        g.frame = holder.bounds
        g.colors = [rgba(1, 1, 1), rgba(0.94, 0.97, 1), rgba(0.80, 0.87, 0.95)]
        g.locations = [0, 0.5, 1]
        g.startPoint = CGPoint(x: 0.36, y: 0.68)
        g.endPoint = CGPoint(x: 1.2, y: 1.52)
        let m = CAShapeLayer()
        m.frame = holder.bounds
        m.path = CGPath(ellipseIn: holder.bounds, transform: nil)
        g.mask = m
        holder.addSublayer(g)
        holder.addSublayer(shape(CGPath(ellipseIn: holder.bounds.insetBy(dx: 0.6, dy: 0.6), transform: nil),
                                 fill: nil, stroke: line, width: 1.2))
        return holder
    }

    private func build() {
        let line = rgba(0.64, 0.74, 0.87, 0.95)
        let coal = rgba(0.13, 0.13, 0.16)

        // gölge
        body.addSublayer(shape(CGPath(ellipseIn: CGRect(x: 25, y: 0, width: 100, height: 10), transform: nil),
                               fill: rgba(0.3, 0.45, 0.65, 0.18)))
        // alt gövde
        body.addSublayer(ball(P(75, 163), 50, line))

        // dal kollar
        let ap = CGMutablePath()
        ap.move(to: P(44, 100)); ap.addLine(to: P(8, 72))
        ap.move(to: P(20, 81)); ap.addLine(to: P(12, 94))
        ap.move(to: P(16, 78)); ap.addLine(to: P(5, 80))
        ap.move(to: P(106, 100)); ap.addLine(to: P(142, 70))
        ap.move(to: P(129, 81)); ap.addLine(to: P(138, 93))
        ap.move(to: P(134, 76)); ap.addLine(to: P(146, 77))
        body.addSublayer(shape(ap, fill: nil, stroke: rgba(0.40, 0.25, 0.13), width: 3.2))

        // orta gövde + düğmeler
        body.addSublayer(ball(P(75, 98), 37, line))
        let buttons: [(CGFloat, CGFloat, CGFloat)] = [(75, 101, 3.6), (75, 118, 3.6), (75, 150, 4.0), (75, 168, 4.0)]
        for (x, y, r) in buttons { body.addSublayer(dot(P(x, y), r, coal)) }

        // kafa
        body.addSublayer(ball(P(75, 50), headR, line))
        for x: CGFloat in [57, 93] { body.addSublayer(dot(P(x, 60), 5.5, rgba(1, 0.55, 0.65, 0.45))) }

        // gözler (kırpmak için ayrı katman)
        for x: CGFloat in [64, 86] {
            let e = CAShapeLayer()
            e.bounds = CGRect(x: 0, y: 0, width: 7, height: 9)
            e.position = P(x, 44)
            e.path = CGPath(ellipseIn: e.bounds, transform: nil)
            e.fillColor = rgba(0.1, 0.1, 0.13)
            e.addSublayer(shape(CGPath(ellipseIn: CGRect(x: 3.8, y: 5.2, width: 2.2, height: 2.2), transform: nil),
                                fill: rgba(1, 1, 1, 0.95)))
            eyes.append(e)
            body.addSublayer(e)
        }

        // havuç burun
        let np = CGMutablePath()
        np.move(to: P(74, 50)); np.addLine(to: P(101, 55.5)); np.addLine(to: P(74, 58)); np.closeSubpath()
        body.addSublayer(shape(np, fill: rgba(1, 0.55, 0.12), stroke: rgba(0.85, 0.38, 0.05), width: 0.8))

        // kömür gülümseme
        for k in 0..<5 {
            let u = CGFloat(k) / 4
            body.addSublayer(dot(P(63 + u * 24, 64 + sin(u * .pi) * 4.5), 1.7, coal))
        }

        // mor atkı
        let purple = rgba(0.49, 0.23, 0.93)
        let light = rgba(0.66, 0.55, 0.98)
        let dark = rgba(0.36, 0.13, 0.71)

        let tp = CGMutablePath()
        tp.move(to: P(85, 80)); tp.addLine(to: P(100, 79)); tp.addLine(to: P(107, 127)); tp.addLine(to: P(93, 130)); tp.closeSubpath()
        body.addSublayer(shape(tp, fill: purple, stroke: dark, width: 1))
        let sp = CGMutablePath()
        sp.move(to: P(89, 96)); sp.addLine(to: P(103, 94.5))
        sp.move(to: P(90.5, 110)); sp.addLine(to: P(105, 108.5))
        let stripes = shape(sp, fill: nil, stroke: light, width: 3.5)
        stripes.lineCap = .butt
        body.addSublayer(stripes)
        let fp = CGMutablePath()
        for k in 0..<5 {
            let u = CGFloat(k) / 4
            let x0 = 93.5 + u * 13, y0 = 129.5 - u * 2.5
            fp.move(to: P(x0, y0)); fp.addLine(to: P(x0 + 0.6, y0 + 6))
        }
        body.addSublayer(shape(fp, fill: nil, stroke: purple, width: 2))

        body.addSublayer(shape(CGPath(roundedRect: CGRect(x: 44, y: Y(87), width: 62, height: 16),
                                      cornerWidth: 8, cornerHeight: 8, transform: nil),
                               fill: purple, stroke: dark, width: 1))
        let bp = CGMutablePath()
        for x in stride(from: CGFloat(52), through: 97, by: 9) {
            bp.move(to: P(x, 73)); bp.addLine(to: P(x - 2, 85))
        }
        body.addSublayer(shape(bp, fill: nil, stroke: light, width: 2.6))
        body.addSublayer(dot(P(88, 80), 7, dark))
        body.addSublayer(dot(P(86.5, 78.5), 2.5, light))

        // kafadaki kar
        cap.actions = noActions
        cap.fillColor = rgba(1, 1, 1)
        cap.strokeColor = line
        cap.lineWidth = 0.8
        body.addSublayer(cap)
        updateCap()
    }

    private func updateCap() {
        let t = headSnow
        guard t > 0.2 else { cap.path = nil; return }
        let c = P(headC.x, headC.y)
        let R = headR
        let p = CGMutablePath()
        let steps = 24
        let a0: CGFloat = .pi * 0.12, a1: CGFloat = .pi * 0.88
        for k in 0...steps {
            let a = a0 + (a1 - a0) * CGFloat(k) / CGFloat(steps)
            let s = sin(a)
            let th = t * s * s * noise[k]
            let pt = CGPoint(x: c.x + cos(a) * (R + th), y: c.y + sin(a) * (R + th))
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        for k in stride(from: steps, through: 0, by: -1) {
            let a = a0 + (a1 - a0) * CGFloat(k) / CGFloat(steps)
            p.addLine(to: CGPoint(x: c.x + cos(a) * (R - 1.5), y: c.y + sin(a) * (R - 1.5)))
        }
        p.closeSubpath()
        cap.path = p
    }

    // MARK: - Kar

    func catches(x: CGFloat, py: CGFloat, y: CGFloat) -> Bool {
        guard !shaking else { return false }
        let dx = x - (originTopLeft.x + headC.x)
        guard abs(dx) < headR * 0.85 else { return false }
        let k = 1 - (dx / headR) * (dx / headR)
        let surf = originTopLeft.y + headC.y - sqrt(max(0, headR * headR - dx * dx)) - headSnow * k
        return py < surf && y >= surf
    }

    func addSnow(_ a: CGFloat) {
        headSnow = min(maxSnow, headSnow + a)
        updateCap()
        if headSnow >= maxSnow * 0.95 && !pendingShake && !shaking {
            pendingShake = true
            perform(#selector(doShake), with: nil, afterDelay: 0.35, inModes: [.common])
        }
    }

    /// Demo için: kafadaki kar miktarını doğrudan ayarlar (kendiliğinden silkelenme eşiğinin altında tutulur).
    func setSnow(_ v: CGFloat) {
        headSnow = min(maxSnow * 0.9, max(0, v))
        updateCap()
    }

    func clear() {
        headSnow = 0
        updateCap()
    }

    @objc private func doShake() {
        pendingShake = false
        shake()
    }

    /// Silkelenip kafasındaki karı döker.
    func shake() {
        guard !shaking else { return }
        shaking = true
        let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        a.values = [0, 0.11, -0.11, 0.09, -0.07, 0.04, 0]
        a.duration = 0.8
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        body.add(a, forKey: "shake")

        let total = headSnow
        let n = 9
        for k in 0..<n {
            let dx = (CGFloat(k) / CGFloat(n - 1) - 0.5) * 2 * headR * 0.8
            let ly = headC.y - sqrt(max(0, headR * headR - dx * dx)) - total * 0.5
            let gp = CGPoint(x: originTopLeft.x + headC.x + dx, y: originTopLeft.y + ly)
            onShed?(gp, CGPoint(x: dx * 3 + rnd(-30, 30), y: rnd(-160, -60)), total * 0.9)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        headSnow = 0
        updateCap()
        CATransaction.commit()
        after(0.85) { [weak self] in self?.shaking = false }
    }

    // MARK: - Göz kırpma

    private func scheduleBlink() {
        perform(#selector(blinkTick), with: nil, afterDelay: Double.random(in: 2.5...6), inModes: [.common])
    }

    @objc private func blinkTick() {
        blinkOnce()
        if Double.random(in: 0...1) < 0.2 {
            perform(#selector(blinkOnce), with: nil, afterDelay: 0.28, inModes: [.common])
        }
        scheduleBlink()
    }

    @objc private func blinkOnce() {
        let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
        a.values = [1, 0.1, 1]
        a.keyTimes = [0, 0.5, 1]
        a.duration = 0.17
        for e in eyes { e.add(a, forKey: "blink") }
    }
}
