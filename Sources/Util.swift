import AppKit
import QuartzCore
import CoreText

/// Örtük Core Animation animasyonlarını kapatır (her karede pozisyon güncellerken gereksiz iş yapılmasın).
let noActions: [String: CAAction] = [
    "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "path": NSNull(),
    "transform": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "contents": NSNull(),
    "shadowPath": NSNull(), "string": NSNull(), "sublayers": NSNull(),
    "onOrderIn": NSNull(), "onOrderOut": NSNull(),
]

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }

@MainActor
func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
    Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        body()
    }
}

func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight, mono: Bool = false) -> NSFont {
    var d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
    if let r = d.withDesign(.rounded) { d = r }
    if mono {
        d = d.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
            ]],
        ])
    }
    return NSFont(descriptor: d, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}

func makeTextLayer(_ str: NSAttributedString, frame: CGRect, scale: CGFloat) -> CATextLayer {
    let t = CATextLayer()
    t.actions = noActions
    t.frame = frame
    t.contentsScale = scale
    t.alignmentMode = .center
    t.isWrapped = false
    t.truncationMode = .none
    t.string = str
    return t
}

/// Kendi katmanını barındıran, tıklamaları hiç yakalamayan görünüm.
final class HostView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        let l = CALayer()
        l.actions = noActions
        layer = l
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) yok") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class PassView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Tüm tıklamaları yakalayıp pencereyi sürükleyen görünüm.
final class DragView: NSView {
    var onDragEnd: (() -> Void)?
    override func hitTest(_ p: NSPoint) -> NSView? { frame.contains(p) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
        window?.performDrag(with: event)
        NSCursor.pop()
        onDragEnd?()
    }
}

/// Kardan adam ve saat için küçük, sürüklenebilir, odak çalmayan pencere.
final class WidgetPanel: NSPanel {
    let dragView: DragView

    init(size: CGSize) {
        dragView = DragView(frame: NSRect(origin: .zero, size: size))
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Kar katmanının hemen altında: kar önünden yağar, havai fişekler üstünde kalır.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        dragView.wantsLayer = true
        contentView = dragView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // macOS pencereyi Dock/menü çubuğundan kaçırmak için kaydırmasın: konduğu yerde dursun.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Kar tanesi, kristal ve parıltı görselleri: bir kez çizilir, GPU'da yeniden kullanılır.
enum Art {
    static let flake: CGImage = makeFlake(64)
    static let crystal: CGImage = makeCrystal(96)
    static let glow: CGImage = makeGlow(32)

    private static func bitmap(_ s: Int) -> CGContext {
        CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    private static func makeFlake(_ s: Int) -> CGImage {
        let ctx = bitmap(s)
        let c = CGFloat(s) / 2
        let r = c * 0.6
        // Hafif gri-mavi hale: beyaz pencerelerin üstünde de görünsün.
        ctx.setShadow(offset: .zero, blur: c * 0.32, color: rgba(0.22, 0.32, 0.48, 0.45))
        ctx.setFillColor(rgba(1, 1, 1, 1))
        ctx.fillEllipse(in: CGRect(x: c - r, y: c - r, width: 2 * r, height: 2 * r))
        return ctx.makeImage()!
    }

    private static func makeCrystal(_ s: Int) -> CGImage {
        let ctx = bitmap(s)
        let c = CGFloat(s) / 2
        ctx.translateBy(x: c, y: c)
        ctx.setShadow(offset: .zero, blur: CGFloat(s) * 0.05, color: rgba(0.2, 0.32, 0.5, 0.6))
        ctx.setStrokeColor(rgba(1, 1, 1, 1))
        ctx.setLineCap(.round)
        ctx.setLineWidth(CGFloat(s) * 0.055)
        let L = c * 0.78
        let branches: [(CGFloat, CGFloat)] = [(0.42, 0.30), (0.68, 0.20)]
        let path = CGMutablePath()
        for i in 0..<6 {
            let t = CGAffineTransform(rotationAngle: CGFloat(i) * .pi / 3)
            path.move(to: .zero, transform: t)
            path.addLine(to: CGPoint(x: 0, y: L), transform: t)
            for (f, bl) in branches {
                let b = L * f, l = L * bl
                path.move(to: CGPoint(x: 0, y: b), transform: t)
                path.addLine(to: CGPoint(x: l * 0.75, y: b + l * 0.75), transform: t)
                path.move(to: CGPoint(x: 0, y: b), transform: t)
                path.addLine(to: CGPoint(x: -l * 0.75, y: b + l * 0.75), transform: t)
            }
        }
        ctx.addPath(path)
        ctx.strokePath()
        return ctx.makeImage()!
    }

    private static func makeGlow(_ s: Int) -> CGImage {
        let ctx = bitmap(s)
        let c = CGFloat(s) / 2
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: [rgba(1, 1, 1, 1), rgba(1, 1, 1, 0.55), rgba(1, 1, 1, 0)] as CFArray,
                           locations: [0, 0.25, 1])!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: c, y: c), startRadius: 0,
                               endCenter: CGPoint(x: c, y: c), endRadius: c, options: [])
        return ctx.makeImage()!
    }
}
