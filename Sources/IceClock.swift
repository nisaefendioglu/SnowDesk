import AppKit
import QuartzCore

/// Buzdan yapılmış gibi görünen, yarı saydam geri sayım saati.
@MainActor
final class IceClock: NSObject {
    static let size = CGSize(width: 330, height: 136)
    static let glass = CGRect(x: 0, y: 20, width: 330, height: 104)

    let effect = NSVisualEffectView()
    let host: HostView
    var onZero: (() -> Void)?

    private var values: [CATextLayer] = []
    private var hideOnFinish: [CALayer] = []
    private var title: CATextLayer!
    private var titleAttrs: [NSAttributedString.Key: Any] = [:]
    private var message: CATextLayer!
    private var target: Date
    private var lastShown = -1
    private var finished = false
    private let scale: CGFloat
    private let ink = NSColor(srgbRed: 0.05, green: 0.27, blue: 0.45, alpha: 1)
    private lazy var valueAttrs: [NSAttributedString.Key: Any] = [
        .font: roundedFont(32, .semibold, mono: true), .foregroundColor: ink,
    ]

    /// 1 Ocak 2027 00:00 (bilgisayarın saat diliminde).
    static var newYear2027: Date {
        var comps = DateComponents()
        comps.year = 2027; comps.month = 1; comps.day = 1
        comps.hour = 0; comps.minute = 0; comps.second = 0
        return Calendar.current.date(from: comps)!
    }

    init(scale: CGFloat, target: Date) {
        self.scale = scale
        self.target = target
        host = HostView(frame: CGRect(origin: .zero, size: IceClock.size))
        super.init()

        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .aqua)
        effect.maskImage = IceClock.mask(20)

        build()
        let t = Timer(timeInterval: 0.25, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        tick()
    }

    func place(in container: NSView, origin: CGPoint) {
        if effect.superview == nil {
            container.addSubview(effect)
            container.addSubview(host)
        }
        host.frame = CGRect(origin: origin, size: IceClock.size)
        effect.frame = IceClock.glass.offsetBy(dx: origin.x, dy: origin.y)
    }

    static func mask(_ r: CGFloat) -> NSImage {
        let e = r * 2 + 1
        let img = NSImage(size: NSSize(width: e, height: e), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }

    private func text(_ s: String, font: NSFont, color: NSColor, kern: CGFloat, frame: CGRect) -> CATextLayer {
        let t = makeTextLayer(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: kern]),
                              frame: frame, scale: scale)
        t.shadowColor = CGColor(gray: 1, alpha: 1)
        t.shadowOpacity = 0.75
        t.shadowRadius = 0.5
        t.shadowOffset = CGSize(width: 0, height: -1)
        return t
    }

    private func build() {
        let L = host.layer!
        let g = IceClock.glass
        let gb = CGRect(origin: .zero, size: g.size)

        // buz renginde yarı saydam katman
        let tint = CAGradientLayer()
        tint.frame = g
        tint.cornerRadius = 20
        tint.masksToBounds = true
        tint.colors = [rgba(0.82, 0.96, 1, 0.55), rgba(0.58, 0.84, 0.98, 0.32)]
        tint.startPoint = CGPoint(x: 0.5, y: 1)
        tint.endPoint = CGPoint(x: 0.5, y: 0)
        L.addSublayer(tint)

        let shine = CAGradientLayer()
        shine.frame = gb
        shine.colors = [rgba(1, 1, 1, 0.5), rgba(1, 1, 1, 0)]
        shine.startPoint = CGPoint(x: 0, y: 1)
        shine.endPoint = CGPoint(x: 0.55, y: 0.35)
        tint.addSublayer(shine)

        // kenarlarda buz kristali benekleri
        var placed = 0
        while placed < 34 {
            let x = rnd(4, g.width - 4), y = rnd(4, g.height - 4)
            let edge = min(x, y, g.width - x, g.height - y)
            guard edge < 16 else { continue }
            let r = rnd(0.6, 1.8)
            let d = CAShapeLayer()
            d.path = CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
            d.fillColor = rgba(1, 1, 1, rnd(0.3, 0.75))
            tint.addSublayer(d)
            placed += 1
        }

        // iç çizgi ve parlayan kenar
        let inner = CAShapeLayer()
        inner.path = CGPath(roundedRect: g.insetBy(dx: 3.5, dy: 3.5), cornerWidth: 16.5, cornerHeight: 16.5, transform: nil)
        inner.fillColor = nil
        inner.strokeColor = rgba(1, 1, 1, 0.4)
        inner.lineWidth = 1
        L.addSublayer(inner)

        let rim = CAShapeLayer()
        rim.path = CGPath(roundedRect: g.insetBy(dx: 0.75, dy: 0.75), cornerWidth: 19.5, cornerHeight: 19.5, transform: nil)
        rim.fillColor = nil
        rim.strokeColor = rgba(0.85, 0.97, 1, 0.95)
        rim.lineWidth = 1.5
        rim.shadowColor = rgba(0.45, 0.85, 1)
        rim.shadowOpacity = 0.9
        rim.shadowRadius = 6
        rim.shadowOffset = .zero
        L.addSublayer(rim)

        // sarkan buz sarkıtları
        let ip = CGMutablePath()
        let pattern: [CGFloat] = [12, 7, 16, 9, 5, 13, 8, 18, 6, 11, 14, 7, 10, 17, 6, 12, 9, 15, 7, 11, 13, 8, 16, 6, 10]
        var x: CGFloat = 24
        var k = 0
        while x < 300 {
            let w = 7 + CGFloat(k % 3) * 2
            let h = pattern[k % pattern.count]
            ip.move(to: CGPoint(x: x, y: 21))
            ip.addQuadCurve(to: CGPoint(x: x + w / 2, y: 21 - h), control: CGPoint(x: x + w * 0.3, y: 21 - h * 0.5))
            ip.addQuadCurve(to: CGPoint(x: x + w, y: 21), control: CGPoint(x: x + w * 0.7, y: 21 - h * 0.5))
            ip.closeSubpath()
            x += w + 4
            k += 1
        }
        let ic = CAShapeLayer()
        ic.path = ip
        ic.fillColor = rgba(0.86, 0.96, 1, 0.78)
        ic.strokeColor = rgba(1, 1, 1, 0.9)
        ic.lineWidth = 0.8
        L.addSublayer(ic)

        // üstünde biraz kar
        let snp = CGMutablePath()
        snp.move(to: CGPoint(x: 12, y: 121))
        for i in 0...60 {
            let u = CGFloat(i) / 60
            let h = sin(u * .pi) * (6 + 3 * sin(u * 23) + 2 * sin(u * 41 + 1))
            snp.addLine(to: CGPoint(x: 12 + u * 306, y: 122 + max(0, h)))
        }
        snp.addLine(to: CGPoint(x: 318, y: 121))
        snp.closeSubpath()
        let sn = CAShapeLayer()
        sn.path = snp
        sn.fillColor = rgba(1, 1, 1, 0.98)
        sn.shadowColor = rgba(0.2, 0.35, 0.55)
        sn.shadowOpacity = 0.3
        sn.shadowRadius = 1.5
        sn.shadowOffset = CGSize(width: 0, height: -0.5)
        sn.shadowPath = snp
        L.addSublayer(sn)

        // yazılar
        title = text("YENİ YILA KALAN", font: roundedFont(10.5, .bold), color: ink.withAlphaComponent(0.85),
                     kern: 2.4, frame: CGRect(x: 0, y: 99, width: 330, height: 16))
        titleAttrs = [.font: roundedFont(10.5, .bold), .foregroundColor: ink.withAlphaComponent(0.85), .kern: 2.4]
        L.addSublayer(title)

        let names = ["GÜN", "SAAT", "DAKİKA", "SANİYE"]
        let cw: CGFloat = 330 / 4
        for i in 0..<4 {
            let v = text("00", font: roundedFont(32, .semibold, mono: true), color: ink, kern: 0,
                         frame: CGRect(x: CGFloat(i) * cw, y: 52, width: cw, height: 40))
            let l = text(names[i], font: roundedFont(9.5, .bold), color: ink.withAlphaComponent(0.7), kern: 1.4,
                         frame: CGRect(x: CGFloat(i) * cw, y: 36, width: cw, height: 14))
            L.addSublayer(v)
            L.addSublayer(l)
            values.append(v)
            hideOnFinish.append(v)
            hideOnFinish.append(l)
            if i > 0 {
                let d = CALayer()
                d.frame = CGRect(x: CGFloat(i) * cw - 0.5, y: 42, width: 1, height: 46)
                d.backgroundColor = rgba(1, 1, 1, 0.6)
                L.addSublayer(d)
                hideOnFinish.append(d)
            }
        }

        message = text("Mutlu Yıllar 2027 ✨", font: roundedFont(25, .heavy), color: ink, kern: 0.5,
                       frame: CGRect(x: 0, y: 52, width: 330, height: 34))
        message.isHidden = true
        L.addSublayer(message)
    }

    /// Hedef tarihi değiştirir (demo çekimi için).
    func setTarget(_ d: Date) {
        target = d
        finished = false
        lastShown = -1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in hideOnFinish { l.isHidden = false }
        message.isHidden = true
        title.string = NSAttributedString(string: "YENİ YILA KALAN", attributes: titleAttrs)
        CATransaction.commit()
        tick()
    }

    @objc private func tick() {
        let rem = target.timeIntervalSinceNow
        if rem <= 0 {
            if !finished {
                finished = true
                showFinished()
                if rem > -3600 { onZero?() }   // yeni yılın ilk saatinde açılırsa da kutla
            }
            return
        }
        let total = Int(rem)
        guard total != lastShown else { return }
        lastShown = total
        let parts = [total / 86400, (total % 86400) / 3600, (total % 3600) / 60, total % 60]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, v) in values.enumerated() {
            v.string = NSAttributedString(string: String(format: "%02d", parts[i]), attributes: valueAttrs)
        }
        CATransaction.commit()
    }

    private func showFinished() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in hideOnFinish { l.isHidden = true }
        title.string = NSAttributedString(string: "HOŞ GELDİN 2027", attributes: [
            .font: roundedFont(10.5, .bold), .foregroundColor: ink.withAlphaComponent(0.85), .kern: 2.4,
        ])
        message.isHidden = false
        CATransaction.commit()
    }
}
