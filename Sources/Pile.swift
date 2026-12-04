import AppKit
import QuartzCore

/// Bir yüzeyde (pencere üst kenarı ya da ekranın altı) biriken kar.
/// Yükseklikler 3 pt genişliğinde sütunlarda tutulur ve tek bir CAShapeLayer ile çizilir.
@MainActor
final class Pile {
    static let colW: CGFloat = 3

    private(set) var heights: [CGFloat]
    var visible: [Bool]
    let maxH: CGFloat
    private(set) var width: CGFloat
    let layer = CAShapeLayer()
    var dirty = false

    init(width: CGFloat, maxH: CGFloat) {
        self.maxH = maxH
        self.width = max(width, Pile.colW)
        let n = max(1, Int((self.width / Pile.colW).rounded(.up)))
        heights = [CGFloat](repeating: 0, count: n)
        visible = [Bool](repeating: true, count: n)
        layer.actions = noActions
        layer.fillColor = rgba(1, 1, 1, 0.97)
        layer.strokeColor = nil
        layer.shadowColor = rgba(0.15, 0.25, 0.4)
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 1.6
        layer.shadowOffset = CGSize(width: 0, height: -0.5)
    }

    var count: Int { heights.count }
    var isEmpty: Bool { !heights.contains(where: { $0 > 0.05 }) }

    func resize(width newW: CGFloat) {
        let w = max(newW, Pile.colW)
        let n = max(1, Int((w / Pile.colW).rounded(.up)))
        width = w
        guard n != heights.count else { dirty = true; return }
        let old = heights
        var nh = [CGFloat](repeating: 0, count: n)
        for i in 0..<n {
            let j = min(old.count - 1, Int(Double(i) * Double(old.count) / Double(n)))
            nh[i] = old[j]
        }
        heights = nh
        visible = [Bool](repeating: true, count: n)
        for i in 0..<n { heights[i] = min(heights[i], limit(i)) }
        dirty = true
    }

    /// Kenarlara doğru incelen üst sınır: kar köşelerden taşar gibi görünür.
    func limit(_ i: Int) -> CGFloat {
        let d = min(CGFloat(i) + 0.5, CGFloat(heights.count - i) - 0.5) * Pile.colW
        return min(maxH, 1 + d * 0.55)
    }

    func column(forLocalX x: CGFloat) -> Int? {
        let i = Int(floor(x / Pile.colW))
        return (i >= 0 && i < heights.count) ? i : nil
    }

    func add(atColumn c: Int, amount: CGFloat, spread: Int) {
        var wsum: CGFloat = 0
        for k in -spread...spread { wsum += CGFloat(spread + 1 - abs(k)) }
        for k in -spread...spread {
            let i = c + k
            guard i >= 0 && i < heights.count else { continue }
            let w = CGFloat(spread + 1 - abs(k)) / wsum
            heights[i] = min(limit(i), heights[i] + amount * w)
        }
        dirty = true
    }

    /// Bir aralıktan kar alır, alınan toplam miktarı döndürür.
    func take(from a: Int, to b: Int, fraction: CGFloat) -> CGFloat {
        let lo = max(0, a), hi = min(heights.count - 1, b)
        guard lo <= hi else { return 0 }
        var s: CGFloat = 0
        for i in lo...hi {
            let t = heights[i] * fraction
            heights[i] -= t
            s += t
        }
        dirty = true
        return s
    }

    func clear() {
        for i in 0..<heights.count { heights[i] = 0 }
        dirty = true
    }

    /// Dik yığınları yanlara yayar: kar tepecikleri yumuşak görünür.
    func relax() {
        let n = heights.count
        guard n > 2 else { return }
        let maxSlope: CGFloat = 1.2
        for _ in 0..<2 {
            for i in 0..<(n - 1) {
                let d = heights[i] - heights[i + 1]
                if abs(d) > maxSlope {
                    let m = (abs(d) - maxSlope) * 0.25 * (d > 0 ? 1 : -1)
                    heights[i] -= m
                    heights[i + 1] += m
                }
            }
        }
        for i in 0..<n { heights[i] = min(heights[i], limit(i)) }
        dirty = true
    }

    func rebuildPath() {
        dirty = false
        let n = heights.count
        var pts: [CGPoint] = []
        pts.reserveCapacity(n + 2)
        pts.append(CGPoint(x: 0, y: 0))
        var any = false
        for i in 0..<n {
            let h = visible[i] ? heights[i] : 0
            if h > 0.3 { any = true }
            pts.append(CGPoint(x: (CGFloat(i) + 0.5) * Pile.colW, y: h))
        }
        pts.append(CGPoint(x: width, y: 0))
        guard any else {
            layer.path = nil
            layer.shadowPath = nil
            return
        }
        let p = CGMutablePath()
        p.move(to: pts[0])
        for i in 1..<(pts.count - 1) {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i])
        }
        p.addLine(to: pts[pts.count - 1])
        p.closeSubpath()
        layer.path = p
        layer.shadowPath = p
    }
}
