import AppKit
import QuartzCore

struct Flake {
    var bx: CGFloat = 0
    var y: CGFloat = 0
    var r: CGFloat = 2
    var vy: CGFloat = 50
    var amp: CGFloat = 10
    var freq: CGFloat = 1
    var phase: CGFloat = 0
    var wind: CGFloat = 1
    var rot: CGFloat = 0
    var spin: CGFloat = 0
    var crystal = false
}

struct Clump {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var mass: CGFloat
}

@MainActor
final class TrackedWindow {
    let id: CGWindowID
    var rect: CGRect            // CG global koordinatlar (sol üst köşe orijin)
    let pile: Pile
    var dormant = false         // başka masaüstünde / küçültülmüş: kar saklanır
    var needsRelax = false
    // sallama algılama
    var lastX: CGFloat
    var lastT: CFTimeInterval
    var dir: CGFloat = 0
    var segX: CGFloat
    var segT: CFTimeInterval
    var reversals: [CFTimeInterval] = []

    init(id: CGWindowID, rect: CGRect, now: CFTimeInterval) {
        self.id = id
        self.rect = rect
        pile = Pile(width: rect.width, maxH: 16)
        lastX = rect.minX
        lastT = now
        segX = rect.minX
        segT = now
    }
}

/// Kar yağışı, birikme, pencere takibi ve dökülen kar topakları.
/// Simülasyon sol-üst orijinli (y aşağı) koordinatlarda çalışır; katmanlara yazarken çevrilir.
@MainActor
final class SnowScene {
    private(set) var W: CGFloat
    private(set) var H: CGFloat
    let root: CALayer
    private let pileLayer = CALayer()
    private let clumpLayer = CALayer()
    private let flakeLayer = CALayer()

    private var flakes: [Flake] = []
    private var flakeLayers: [CALayer] = []
    private var clumps: [Clump] = []
    private var clumpLayers: [CALayer] = []
    private let maxClumps = 240

    private var windows: [CGWindowID: TrackedWindow] = [:]
    private var order: [CGWindowID] = []
    private var ordered: [TrackedWindow] = []   // önden arkaya
    let ground: Pile
    private var groundNeedsRelax = false
    weak var snowman: Snowman?
    /// Sadece test kipinde (--snapshot) birikmeyi hızlandırmak için.
    var boost: CGFloat = 1
    var debugWindowRects: [CGRect] { ordered.map { $0.rect } }

    private var t: CGFloat = 0
    private let pid = Int(getpid())
    private var lastPoll: CFTimeInterval = 0
    private var activeUntil: CFTimeInterval = 0
    private var lastRelax: CFTimeInterval = 0
    private var lastPaths: CFTimeInterval = 0
    private var lastSweep: CFTimeInterval = 0

    init(root: CALayer, size: CGSize) {
        W = size.width
        H = size.height
        self.root = root
        ground = Pile(width: size.width, maxH: 26)
        for l in [pileLayer, clumpLayer, flakeLayer] {
            l.actions = noActions
            l.frame = CGRect(origin: .zero, size: size)
            root.addSublayer(l)
        }
        ground.layer.frame = CGRect(x: 0, y: -1, width: W, height: ground.maxH + 8)
        pileLayer.addSublayer(ground.layer)
    }

    // MARK: - Ayarlar

    func setFlakeCount(_ n: Int) {
        while flakes.count < n {
            var f = Flake()
            spawn(&f, initial: true)
            let l = CALayer()
            l.actions = noActions
            configure(l, f)
            flakes.append(f)
            flakeLayers.append(l)
            flakeLayer.addSublayer(l)
        }
        while flakes.count > n {
            flakes.removeLast()
            flakeLayers.removeLast().removeFromSuperlayer()
        }
    }

    func setVisible(_ on: Bool) {
        pileLayer.isHidden = !on
        clumpLayer.isHidden = !on
        flakeLayer.isHidden = !on
    }

    func clearAll() {
        for w in windows.values { w.pile.clear(); w.pile.rebuildPath() }
        ground.clear()
        ground.rebuildPath()
        for l in clumpLayers { l.removeFromSuperlayer() }
        clumps.removeAll()
        clumpLayers.removeAll()
        snowman?.clear()
    }

    func resize(_ size: CGSize) {
        W = size.width
        H = size.height
        for l in [pileLayer, clumpLayer, flakeLayer] { l.frame = CGRect(origin: .zero, size: size) }
        ground.resize(width: W)
        ground.layer.frame = CGRect(x: 0, y: -1, width: W, height: ground.maxH + 8)
        recomputeMasks()
    }

    // MARK: - Kare

    func tick(dt: CGFloat, now: CFTimeInterval) {
        t += dt
        // Pencere hareket ederken 30 Hz, dururken 10 Hz yokla: sallamayı yakalar, boşta az iş yapar.
        let interval: CFTimeInterval = now < activeUntil ? 1.0 / 30 : 1.0 / 10
        if now - lastPoll >= interval - 0.002 {
            lastPoll = now
            pollWindows(now: now)
        }

        let wind = 9 * sin(t * 0.07) + 5 * sin(t * 0.23 + 1.3)
        for i in 0..<flakes.count {
            var f = flakes[i]
            let py = f.y
            f.y += f.vy * dt
            f.bx += wind * f.wind * dt
            let x = f.bx + f.amp * sin(f.phase + t * f.freq)
            let l = flakeLayers[i]
            if collide(x: x, py: py, y: f.y, amount: f.r * 0.9 * boost, spread: 1, isClump: false)
                || f.y > H + 20 || x < -90 || x > W + 90 {
                spawn(&f, initial: false)
                configure(l, f)
            } else {
                l.position = CGPoint(x: x, y: H - f.y)
                if f.crystal {
                    f.rot += f.spin * dt
                    l.setAffineTransform(CGAffineTransform(rotationAngle: f.rot))
                }
            }
            flakes[i] = f
        }

        updateClumps(dt: dt)

        if now - lastRelax > 0.35 {
            lastRelax = now
            for w in ordered where w.needsRelax { w.pile.relax(); w.needsRelax = false }
            if groundNeedsRelax { ground.relax(); groundNeedsRelax = false }
        }
        if now - lastPaths > 0.08 {
            lastPaths = now
            for w in ordered where w.pile.dirty { w.pile.rebuildPath() }
            if ground.dirty { ground.rebuildPath() }
        }
        if now - lastSweep > 10 {
            lastSweep = now
            sweepDormant()
        }
    }

    // MARK: - Kar taneleri

    private func spawn(_ f: inout Flake, initial: Bool) {
        let u = CGFloat.random(in: 0...1)
        f.r = 1.1 + pow(u, 1.8) * 3.4
        f.crystal = f.r > 3.2 && Bool.random()
        f.vy = 22 + f.r * 13 + rnd(0, 14)
        f.amp = rnd(5, 26)
        f.freq = rnd(0.25, 0.95) * 2 * .pi
        f.phase = rnd(0, 2 * .pi)
        f.wind = 0.5 + f.r * 0.18
        f.spin = rnd(-0.8, 0.8)
        f.rot = rnd(0, 2 * .pi)
        f.bx = rnd(-40, W + 40)
        f.y = initial ? -rnd(0, H) : -rnd(10, 60)
    }

    private func configure(_ l: CALayer, _ f: Flake) {
        let s = f.crystal ? f.r * 3.8 : f.r * 3.4
        l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        l.contents = f.crystal ? Art.crystal : Art.flake
        l.opacity = Float(0.55 + (f.r - 1.1) / 3.4 * 0.45)
        l.setAffineTransform(f.crystal ? CGAffineTransform(rotationAngle: f.rot) : .identity)
        l.position = CGPoint(x: f.bx, y: H - f.y)
    }

    /// py → y arasında bir yüzeyi geçen tanenin konduğu yeri bulur ve oraya kar ekler.
    private func collide(x: CGFloat, py: CGFloat, y: CGFloat, amount: CGFloat, spread: Int, isClump: Bool) -> Bool {
        if !isClump, let sm = snowman, sm.catches(x: x, py: py, y: y) {
            sm.addSnow(amount / max(1, boost) * 0.35)   // hızlandırma kafayı etkilemesin
            return true
        }
        for w in ordered {
            let r = w.rect
            if x < r.minX || x >= r.maxX { continue }
            let p = w.pile
            let c = Int((x - r.minX) / Pile.colW)
            if c >= p.count || !p.visible[c] { continue }
            let s = r.minY - p.heights[c]
            if py < s && y >= s {
                p.add(atColumn: c, amount: amount, spread: spread)
                w.needsRelax = true
                return true
            }
        }
        if let c = ground.column(forLocalX: x), y >= H - ground.heights[c] {
            ground.add(atColumn: c, amount: isClump ? amount : amount * 0.8, spread: spread)
            groundNeedsRelax = true
            return true
        }
        return false
    }

    // MARK: - Dökülen kar topakları

    func spawnClump(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, mass: CGFloat) {
        guard mass > 0.2 else { return }
        if clumps.count >= maxClumps {
            if let c = ground.column(forLocalX: x) { ground.add(atColumn: c, amount: mass, spread: 2) }
            return
        }
        clumps.append(Clump(x: x, y: y, vx: vx, vy: vy, mass: mass))
        let l = CALayer()
        l.actions = noActions
        l.contents = Art.flake
        let s = min(22, 6 + sqrt(mass) * 3)
        l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        l.position = CGPoint(x: x, y: H - y)
        clumpLayer.addSublayer(l)
        clumpLayers.append(l)
    }

    private func updateClumps(dt: CGFloat) {
        var i = 0
        while i < clumps.count {
            var c = clumps[i]
            let py = c.y
            c.vy += 1100 * dt
            c.x += c.vx * dt
            c.y += c.vy * dt
            c.vx *= (1 - 1.5 * dt)
            if collide(x: c.x, py: py, y: c.y, amount: c.mass, spread: 2, isClump: true) || c.y > H + 30 {
                let l = clumpLayers[i]
                l.removeFromSuperlayer()
                let last = clumps.count - 1
                clumps.swapAt(i, last); clumps.removeLast()
                clumpLayers.swapAt(i, last); clumpLayers.removeLast()
                continue
            }
            clumps[i] = c
            clumpLayers[i].position = CGPoint(x: c.x, y: H - c.y)
            i += 1
        }
    }

    // MARK: - Pencere takibi

    private func pollWindows(now: CFTimeInterval) {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return }
        var seen: [CGWindowID] = []
        var changed = false
        for d in info {
            guard let layerNum = d[kCGWindowLayer as String] as? Int, layerNum == 0,
                  let owner = d[kCGWindowOwnerPID as String] as? Int, owner != pid,
                  let num = d[kCGWindowNumber as String] as? Int,
                  let b = d[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary)
            else { continue }
            let alpha = d[kCGWindowAlpha as String] as? Double ?? 1
            guard alpha > 0.05, rect.width >= 120, rect.height >= 60,
                  rect.minY > 4, rect.minY < H - 30,          // tam ekran pencereler ve ekran dışı hariç
                  rect.maxX > 20, rect.minX < W - 20 else { continue }
            let id = CGWindowID(num)
            seen.append(id)
            if let w = windows[id] {
                if w.dormant {
                    w.dormant = false
                    w.pile.layer.isHidden = false
                    changed = true
                }
                if w.rect != rect {
                    if abs(w.rect.width - rect.width) > 0.5 { w.pile.resize(width: rect.width) }
                    trackShake(w, rect: rect, now: now)
                    w.rect = rect
                    changed = true
                    activeUntil = now + 1.2
                } else {
                    w.lastX = rect.minX
                    w.lastT = now
                    if now - w.segT > 0.9 { w.dir = 0 }
                }
            } else {
                let w = TrackedWindow(id: id, rect: rect, now: now)
                windows[id] = w
                pileLayer.addSublayer(w.pile.layer)
                changed = true
            }
        }

        let seenSet = Set(seen)
        let missing = order.filter { !seenSet.contains($0) }
        if !missing.isEmpty {
            let all = allWindowIDs()
            for id in missing {
                guard let w = windows[id], !w.dormant else { continue }
                if all.contains(id) {
                    // Küçültüldü, gizlendi ya da başka masaüstünde: kar saklansın.
                    w.dormant = true
                    w.pile.layer.isHidden = true
                } else {
                    // Kapandı: üstündeki kar aşağı düşsün.
                    spill(w)
                    w.pile.layer.removeFromSuperlayer()
                    windows[id] = nil
                }
            }
            changed = true
        }

        if changed || seen != order {
            order = seen
            ordered = seen.compactMap { windows[$0] }
            recomputeMasks()
        }
    }

    private func allWindowIDs() -> Set<CGWindowID> {
        guard let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var s = Set<CGWindowID>()
        for d in info {
            if let n = d[kCGWindowNumber as String] as? Int { s.insert(CGWindowID(n)) }
        }
        return s
    }

    private func sweepDormant() {
        let dormant = windows.values.filter { $0.dormant }
        guard !dormant.isEmpty else { return }
        let all = allWindowIDs()
        for w in dormant where !all.contains(w.id) {
            w.pile.layer.removeFromSuperlayer()
            windows[w.id] = nil
        }
    }

    /// Önde duran pencerelerin örttüğü kar sütunlarını gizler, katman konumlarını günceller.
    private func recomputeMasks() {
        for k in 0..<ordered.count {
            let w = ordered[k]
            let r = w.rect
            let ly = r.minY - 2
            var blockers: [CGRect] = []
            for j in 0..<k {
                let o = ordered[j].rect
                if ly >= o.minY && ly <= o.maxY && o.maxX > r.minX && o.minX < r.maxX { blockers.append(o) }
            }
            let p = w.pile
            var changed = false
            for i in 0..<p.count {
                let px = r.minX + (CGFloat(i) + 0.5) * Pile.colW
                var v = px >= 0 && px <= W
                if v {
                    for o in blockers where px >= o.minX && px <= o.maxX { v = false; break }
                }
                if p.visible[i] != v { p.visible[i] = v; changed = true }
            }
            if changed { p.dirty = true }
            p.layer.frame = CGRect(x: r.minX, y: H - r.minY - 1, width: r.width, height: p.maxH + 8)
        }
    }

    private func trackShake(_ w: TrackedWindow, rect: CGRect, now: CFTimeInterval) {
        let x = rect.minX
        let dx = x - w.lastX
        if abs(dx) > 0.5 {
            let s: CGFloat = dx > 0 ? 1 : -1
            if w.dir == 0 || now - w.segT > 0.9 {
                w.dir = s
                w.segX = w.lastX
                w.segT = w.lastT
            } else if s != w.dir {
                let amp = abs(w.lastX - w.segX)
                let dur = max(0.03, w.lastT - w.segT)
                if amp > 14 && dur < 0.7 { w.reversals.append(now) }
                w.reversals.removeAll { now - $0 > 1.3 }
                if w.reversals.count >= 2 && !w.pile.isEmpty {
                    let speed = min(600, amp / CGFloat(dur))
                    shed(w, fraction: 0.6, segments: Int.random(in: 2...3), vx: w.dir * speed * 0.45)
                }
                w.dir = s
                w.segX = w.lastX
                w.segT = w.lastT
            }
        }
        w.lastX = x
        w.lastT = now
    }

    /// Sallanan pencereden kar parça parça dökülür.
    private func shed(_ w: TrackedWindow, fraction: CGFloat, segments: Int, vx: CGFloat) {
        let p = w.pile
        let n = p.count
        guard n > 0 else { return }
        let r = w.rect
        for _ in 0..<segments {
            let len = min(n, Int.random(in: 8...28))
            let start = Int.random(in: 0...(n - len))
            var c = start
            while c < start + len {
                let m = p.take(from: c, to: min(n - 1, c + 3), fraction: fraction * rnd(0.6, 1.0))
                if m > 0.3 && p.visible[c] {
                    spawnClump(x: r.minX + (CGFloat(c) + 2) * Pile.colW, y: r.minY + 3,
                               vx: vx + rnd(-40, 40), vy: rnd(-20, 60), mass: m)
                }
                c += 4
            }
        }
        w.needsRelax = true
    }

    /// Kapanan pencerenin karının tamamı düşer.
    private func spill(_ w: TrackedWindow) {
        let p = w.pile
        let r = w.rect
        var c = 0
        while c < p.count {
            let m = p.take(from: c, to: min(p.count - 1, c + 3), fraction: 1)
            if m > 0.3 && p.visible[c] {
                spawnClump(x: r.minX + (CGFloat(c) + 2) * Pile.colW, y: r.minY - 4,
                           vx: rnd(-25, 25), vy: rnd(-40, 30), mass: m)
            }
            c += 4
        }
    }
}
