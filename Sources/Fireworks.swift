import AppKit
import QuartzCore

/// Tam ekran havai fişek ve "Mutlu Yıllar 2027" yazısı. Parçacıklar GPU'da (CAEmitterLayer) çizilir.
@MainActor
final class Fireworks: NSObject {
    let host: HostView
    private var running = false
    private var endTime: CFTimeInterval = 0
    private var title: CALayer?
    private let scale: CGFloat
    /// Kutlamanın sığacağı alan (katman koordinatları). nil → tüm ekran.
    var focus: CGRect?
    private let palette: [CGColor] = [
        rgba(1.0, 0.82, 0.30), rgba(0.66, 0.42, 1.0), rgba(1.0, 0.42, 0.72), rgba(0.35, 0.85, 1.0),
        rgba(0.45, 1.0, 0.60), rgba(1.0, 0.35, 0.35), rgba(0.80, 0.60, 1.0),
    ]

    init(frame: CGRect, scale: CGFloat) {
        host = HostView(frame: frame)
        self.scale = scale
        super.init()
    }

    func start(duration: TimeInterval) {
        endTime = max(endTime, CACurrentMediaTime() + duration)
        if !running {
            running = true
            showTitle()
            launchTick()
        }
    }

    @objc private func launchTick() {
        guard running else { return }
        if CACurrentMediaTime() >= endTime { finish(); return }
        let n = Double.random(in: 0...1) < 0.35 ? 2 : 1
        for _ in 0..<n { launchRocket() }
        perform(#selector(launchTick), with: nil, afterDelay: Double.random(in: 0.22...0.7), inModes: [.common])
    }

    private func launchRocket() {
        guard let root = host.layer else { return }
        let area = focus ?? host.bounds
        let target = CGPoint(x: rnd(area.minX + area.width * 0.12, area.maxX - area.width * 0.12),
                             y: rnd(area.minY + area.height * 0.45, area.minY + area.height * 0.9))
        let spread = min(90, area.width * 0.12)
        let start = CGPoint(x: target.x + rnd(-spread, spread), y: -10)
        let color = palette.randomElement()!

        let rocket = CAEmitterLayer()
        rocket.frame = host.bounds
        rocket.renderMode = .additive
        rocket.emitterShape = .point
        rocket.emitterPosition = target

        let head = CAEmitterCell()
        head.contents = Art.glow
        head.birthRate = 120
        head.lifetime = 0.08
        head.velocity = 0
        head.scale = 0.35
        head.color = rgba(1, 0.95, 0.85)

        let trail = CAEmitterCell()
        trail.contents = Art.glow
        trail.birthRate = 140
        trail.lifetime = 0.6
        trail.lifetimeRange = 0.2
        trail.velocity = 18
        trail.velocityRange = 12
        trail.emissionLongitude = -.pi / 2
        trail.emissionRange = .pi / 6
        trail.yAcceleration = -40
        trail.scale = 0.16
        trail.scaleSpeed = -0.22
        trail.alphaSpeed = -1.6
        trail.color = color

        rocket.emitterCells = [head, trail]
        let dur = Double.random(in: 0.9...1.35)
        let a = CABasicAnimation(keyPath: "emitterPosition")
        a.fromValue = NSValue(point: start)
        a.toValue = NSValue(point: target)
        a.duration = dur
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        rocket.add(a, forKey: "rise")
        root.addSublayer(rocket)

        after(dur) { [weak self] in
            rocket.birthRate = 0
            self?.explode(at: target, color: color)
            after(0.8) { rocket.removeFromSuperlayer() }
        }
    }

    private func explode(at p: CGPoint, color: CGColor) {
        guard let root = host.layer else { return }
        let e = CAEmitterLayer()
        e.frame = host.bounds
        e.renderMode = .additive
        e.emitterPosition = p
        let style = Int.random(in: 0..<3)
        if style == 1 {
            e.emitterShape = .circle
            e.emitterMode = .outline
            e.emitterSize = CGSize(width: 6, height: 6)
        } else {
            e.emitterShape = .point
        }

        let spark = CAEmitterCell()
        spark.contents = Art.glow
        spark.birthRate = style == 2 ? 5200 : 3800
        spark.lifetime = 1.8
        spark.lifetimeRange = 0.5
        spark.velocity = style == 1 ? 210 : 175
        spark.velocityRange = style == 1 ? 10 : 85
        spark.emissionRange = .pi * 2
        spark.yAcceleration = -115
        spark.scale = 0.3
        spark.scaleRange = 0.1
        spark.scaleSpeed = -0.1
        spark.alphaSpeed = -0.5
        spark.color = color
        spark.redRange = 0.15
        spark.greenRange = 0.15
        spark.blueRange = 0.15

        let glitter = CAEmitterCell()
        glitter.contents = Art.glow
        glitter.birthRate = 1300
        glitter.lifetime = 2.6
        glitter.lifetimeRange = 0.7
        glitter.velocity = 110
        glitter.velocityRange = 70
        glitter.emissionRange = .pi * 2
        glitter.yAcceleration = -80
        glitter.scale = 0.12
        glitter.scaleRange = 0.05
        glitter.alphaSpeed = -0.35
        glitter.alphaRange = 0.3
        glitter.color = rgba(1, 0.97, 0.9)

        e.emitterCells = [spark, glitter]
        root.addSublayer(e)

        let flash = CALayer()
        flash.contents = Art.glow
        flash.bounds = CGRect(x: 0, y: 0, width: 160, height: 160)
        flash.position = p
        flash.opacity = 0
        let fo = CABasicAnimation(keyPath: "opacity")
        fo.fromValue = 0.85
        fo.toValue = 0
        fo.duration = 0.45
        let fs = CABasicAnimation(keyPath: "transform.scale")
        fs.fromValue = 0.3
        fs.toValue = 1.4
        fs.duration = 0.45
        flash.add(fo, forKey: "o")
        flash.add(fs, forKey: "s")
        root.addSublayer(flash)

        after(0.07) { e.birthRate = 0 }
        after(3.4) {
            e.removeFromSuperlayer()
            flash.removeFromSuperlayer()
        }
    }

    private func showTitle() {
        guard let root = host.layer else { return }
        title?.removeFromSuperlayer()
        let a = focus ?? host.bounds
        let vertical = a.width < a.height
        let fs = vertical ? a.width / 7.2 : min(a.width * 0.085, 140)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineHeightMultiple = 0.92
        let str = NSAttributedString(string: vertical ? "Mutlu Yıllar\n2027" : "Mutlu Yıllar 2027", attributes: [
            .font: roundedFont(fs, .heavy), .foregroundColor: NSColor.white, .kern: 1.5, .paragraphStyle: para,
        ])
        let ts = str.boundingRect(with: CGSize(width: 10000, height: 10000),
                                  options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        let c = CALayer()
        c.frame = CGRect(x: a.midX - (ts.width + 60) / 2, y: a.minY + a.height * 0.52 - ts.height / 2,
                         width: ts.width + 60, height: ts.height + 12)

        let glowText = makeTextLayer(str, frame: c.bounds, scale: scale)
        glowText.isWrapped = true
        glowText.shadowColor = rgba(0.7, 0.4, 1)
        glowText.shadowOpacity = 1
        glowText.shadowRadius = 22
        glowText.shadowOffset = .zero

        let grad = CAGradientLayer()
        grad.frame = c.bounds
        grad.colors = [rgba(1, 0.86, 0.4), rgba(1, 0.6, 0.82), rgba(0.78, 0.6, 1)]
        grad.startPoint = CGPoint(x: 0, y: 0.5)
        grad.endPoint = CGPoint(x: 1, y: 0.5)
        let maskText = makeTextLayer(str, frame: c.bounds, scale: scale)
        maskText.isWrapped = true
        grad.mask = maskText

        c.addSublayer(glowText)
        c.addSublayer(grad)

        let sp = CASpringAnimation(keyPath: "transform.scale")
        sp.fromValue = 0.2
        sp.toValue = 1
        sp.damping = 9
        sp.stiffness = 110
        sp.mass = 1
        sp.duration = sp.settlingDuration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.5
        c.add(sp, forKey: "pop")
        c.add(fade, forKey: "fade")
        root.addSublayer(c)
        title = c

        after(1.6) { [weak c] in
            guard let c else { return }
            let pulse = CABasicAnimation(keyPath: "transform.scale")
            pulse.fromValue = 1
            pulse.toValue = 1.045
            pulse.duration = 1.1
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            c.add(pulse, forKey: "pulse")
        }
    }

    private func finish() {
        running = false
        endTime = 0
        guard let t = title else { return }
        title = nil
        let f = CABasicAnimation(keyPath: "opacity")
        f.fromValue = 1
        f.toValue = 0
        f.duration = 1.5
        t.opacity = 0
        t.add(f, forKey: "out")
        after(1.6) { t.removeFromSuperlayer() }
    }
}
