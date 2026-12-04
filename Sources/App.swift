import AppKit
import QuartzCore

enum Density: Int, CaseIterable {
    case low = 0, medium, high
    var title: String { ["Az", "Orta", "Çok"][rawValue] }
    var count: Int { [110, 240, 480][rawValue] }
}

final class OverlayWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class Controller: NSObject {
    private var window: OverlayWindow!
    private var container: PassView!
    private var snowHost: HostView!
    private var snowmanHost: HostView!
    var scene: SnowScene!
    var snowman: Snowman!
    var clock: IceClock!
    var fireworks: Fireworks!

    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var densityItems: [NSMenuItem] = []

    var snowmanPanel: WidgetPanel!
    var clockPanel: WidgetPanel!

    private let countdownTarget = IceClock.newYear2027

    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var activity: NSObjectProtocol?
    private let launchedAt = Date()
    private var frameCount = 0
    private var tickTime: CFTimeInterval = 0
    private var snowing = true
    private var asleep = false
    private var density: Density = .medium
    private let defaults = UserDefaults.standard

    func start() {
        // App Nap zamanlayıcıları yavaşlatıp karı takıltılı yapmasın (bilgisayarın uykuya geçmesine engel olmaz).
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                         reason: "Kar animasyonu ve geri sayım")
        if defaults.object(forKey: "snowing") != nil { snowing = defaults.bool(forKey: "snowing") }
        if defaults.object(forKey: "density") != nil {
            density = Density(rawValue: defaults.integer(forKey: "density")) ?? .medium
        }
        buildOverlay()
        buildMenu()
        observe()
        applyState()
        startSnapshotModeIfRequested()
    }

    /// Demo çekimi öncesi: çok yoğun kar, temiz başlangıç.
    func prepareDemo() {
        snowing = true
        applyState()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.setFlakeCount(Density.high.count)
        scene.clearAll()
        CATransaction.commit()
    }

    // MARK: - Test kipi: --snapshot <png> <saniye> [--celebrate]

    private func startSnapshotModeIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 2 < args.count,
              let secs = Double(args[i + 2]) else { return }
        let path = args[i + 1]
        snowing = true
        applyState()
        scene.boost = 12
        if args.contains("--celebrate") {
            after(max(0, secs - 3)) { [weak self] in self?.fireworks.start(duration: 10) }
        }
        let armed = Date()
        after(secs) { [weak self] in
            try? "armedAfterLaunch=\(armed.timeIntervalSince(self?.launchedAt ?? armed)) firedAfterArm=\(-armed.timeIntervalSinceNow)\n".write(toFile: path + ".timing.txt", atomically: true, encoding: .utf8)
            self?.writeSnapshot(path)
            NSApp.terminate(nil)
        }
    }

    private func writeSnapshot(_ path: String) {
        guard let layer = container.layer else { return }
        let scale = window.backingScaleFactor
        let size = container.bounds.size
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(rgba(0.16, 0.17, 0.22))
        ctx.fill(CGRect(origin: .zero, size: size))
        // takip edilen pencereler (bağlam için gri kutular)
        for r in scene.debugWindowRects {
            ctx.setFillColor(rgba(0.32, 0.34, 0.40))
            ctx.fill(CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height))
            ctx.setStrokeColor(rgba(0.6, 0.62, 0.7))
            ctx.stroke(CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height))
        }
        for p in [clockPanel, snowmanPanel] {
            guard let p, let l = p.contentView?.layer else { continue }
            ctx.saveGState()
            ctx.translateBy(x: p.frame.minX - window.frame.minX, y: p.frame.minY - window.frame.minY)
            l.render(in: ctx)
            ctx.restoreGState()
        }
        layer.render(in: ctx)
        let info = "overlay=\(NSStringFromRect(window.frame)) clock=\(NSStringFromRect(clockPanel.frame)) snowman=\(NSStringFromRect(snowmanPanel.frame)) remaining=\(countdownTarget.timeIntervalSinceNow) sinceLaunch=\(-launchedAt.timeIntervalSinceNow) frames=\(frameCount) avgTickMs=\(frameCount > 0 ? tickTime / Double(frameCount) * 1000 : 0)\n"
        try? info.write(toFile: path + ".txt", atomically: true, encoding: .utf8)
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    // MARK: - Pencere

    private var mainScreen: NSScreen { NSScreen.screens.first ?? NSScreen.main! }

    private func buildOverlay() {
        let screen = mainScreen
        let frame = screen.frame
        let scale = screen.backingScaleFactor

        window = OverlayWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none

        container = PassView(frame: NSRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        window.contentView = container

        snowHost = HostView(frame: container.bounds)
        snowHost.autoresizingMask = [.width, .height]
        snowHost.layer?.contentsScale = scale
        container.addSubview(snowHost)
        scene = SnowScene(root: snowHost.layer!, size: frame.size)

        fireworks = Fireworks(frame: container.bounds, scale: scale)
        fireworks.host.autoresizingMask = [.width, .height]
        container.addSubview(fireworks.host)

        // Saat: kendi sürüklenebilir penceresinde
        clock = IceClock(scale: scale, target: countdownTarget)
        clock.onZero = { [weak self] in self?.fireworks.start(duration: 180) }
        clockPanel = WidgetPanel(size: IceClock.size)
        clock.place(in: clockPanel.dragView, origin: .zero)
        clockPanel.dragView.onDragEnd = { [weak self] in self?.savePositions() }

        // Kardan adam: kendi sürüklenebilir penceresinde
        snowmanPanel = WidgetPanel(size: Snowman.size)
        snowmanHost = HostView(frame: NSRect(origin: .zero, size: Snowman.size))
        snowmanPanel.dragView.addSubview(snowmanHost)
        snowman = Snowman(host: snowmanHost.layer!)
        scene.snowman = snowman
        snowman.onShed = { [weak self] p, v, m in
            self?.scene.spawnClump(x: p.x, y: p.y, vx: v.x, vy: v.y, mass: m)
        }
        snowmanPanel.dragView.onDragEnd = { [weak self] in self?.savePositions() }

        window.setFrame(frame, display: true)
        placePanels()
        clockPanel.orderFrontRegardless()
        snowmanPanel.orderFrontRegardless()
        window.orderFrontRegardless()
        scene.setFlakeCount(density.count)
    }

    /// Kayıtlı konumları geri yükler; yoksa ya da ekran dışındaysa sağ alt köşeye koyar.
    private func placePanels() {
        let sf = mainScreen.frame
        let smDefault = NSPoint(x: sf.maxX - Snowman.size.width - 24, y: sf.minY)
        let ckDefault = NSPoint(x: smDefault.x - IceClock.size.width + 8, y: sf.minY + 30)
        snowmanPanel.setFrameOrigin(savedOrigin("snowmanOrigin", size: Snowman.size) ?? smDefault)
        clockPanel.setFrameOrigin(savedOrigin("clockOrigin", size: IceClock.size) ?? ckDefault)
        syncSnowmanPosition()
    }

    private func savedOrigin(_ key: String, size: CGSize) -> NSPoint? {
        guard let s = defaults.string(forKey: key) else { return nil }
        let p = NSPointFromString(s)
        let r = NSRect(origin: p, size: size)
        // En az yarısı bir ekranda görünüyorsa kabul et.
        let ok = NSScreen.screens.contains { sc in
            let i = sc.frame.intersection(r)
            return !i.isNull && i.width * i.height >= size.width * size.height * 0.5
        }
        return ok ? p : nil
    }

    private func savePositions() {
        defaults.set(NSStringFromPoint(snowmanPanel.frame.origin), forKey: "snowmanOrigin")
        defaults.set(NSStringFromPoint(clockPanel.frame.origin), forKey: "clockOrigin")
        syncSnowmanPosition()
    }

    /// Kar simülasyonu kardan adamın kafasını nerede arayacağını bilsin (sol üst orijinli ekran koordinatları).
    func syncSnowmanPosition() {
        let sf = mainScreen.frame
        let f = snowmanPanel.frame
        snowman.originTopLeft = CGPoint(x: f.minX - sf.minX, y: sf.maxY - f.maxY)
    }

    // MARK: - Menü çubuğu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            let img = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Yılbaşı Karı")
            img?.isTemplate = true
            b.image = img
            b.toolTip = "Yılbaşı Karı"
        }
        let menu = NSMenu()

        toggleItem = NSMenuItem(title: "Kar Yağsın", action: #selector(toggleSnow), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let densityItem = NSMenuItem(title: "Yoğunluk", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for d in Density.allCases {
            let it = NSMenuItem(title: d.title, action: #selector(pickDensity(_:)), keyEquivalent: "")
            it.target = self
            it.tag = d.rawValue
            sub.addItem(it)
            densityItems.append(it)
        }
        densityItem.submenu = sub
        menu.addItem(densityItem)

        menu.addItem(.separator())
        let clear = NSMenuItem(title: "Biriken Karı Temizle", action: #selector(clearSnow), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
        let preview = NSMenuItem(title: "Kutlamayı Önizle", action: #selector(previewCelebration), keyEquivalent: "")
        preview.target = self
        menu.addItem(preview)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Çıkış", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshMenu()
    }

    private func refreshMenu() {
        toggleItem?.state = snowing ? .on : .off
        for it in densityItems { it.state = it.tag == density.rawValue ? .on : .off }
    }

    @objc private func toggleSnow() {
        snowing.toggle()
        defaults.set(snowing, forKey: "snowing")
        applyState()
    }

    @objc private func pickDensity(_ sender: NSMenuItem) {
        guard let d = Density(rawValue: sender.tag) else { return }
        density = d
        defaults.set(d.rawValue, forKey: "density")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.setFlakeCount(d.count)
        CATransaction.commit()
        refreshMenu()
    }

    @objc private func clearSnow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.clearAll()
        CATransaction.commit()
    }

    @objc private func previewCelebration() {
        fireworks.start(duration: 15)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Çalışma durumu

    private func applyState() {
        scene.setVisible(snowing)
        let shouldRun = snowing && !asleep
        if shouldRun && timer == nil {
            lastTick = CACurrentMediaTime()
            let t = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(frameTick), userInfo: nil, repeats: true)
            t.tolerance = 0.004
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !shouldRun {
            timer?.invalidate()
            timer = nil
        }
        refreshMenu()
    }

    @objc private func frameTick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTick))
        lastTick = now
        syncSnowmanPosition()   // sürüklenirken de kar kafasına doğru yere konsun
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.tick(dt: dt, now: now)
        CATransaction.commit()
        frameCount += 1
        tickTime += CACurrentMediaTime() - now
    }

    private func observe() {
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(self, selector: #selector(goSleep(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wnc.addObserver(self, selector: #selector(wake(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wnc.addObserver(self, selector: #selector(goSleep(_:)), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wnc.addObserver(self, selector: #selector(wake(_:)), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(goSleep(_:)), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(wake(_:)), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func goSleep(_ n: Notification) {
        asleep = true
        applyState()
    }

    @objc private func wake(_ n: Notification) {
        asleep = false
        applyState()
    }

    @objc private func screensChanged(_ n: Notification) {
        let frame = mainScreen.frame
        window.setFrame(frame, display: true)
        container.frame = NSRect(origin: .zero, size: frame.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.resize(frame.size)
        CATransaction.commit()
        placePanels()
    }
}

@main
struct YilbasiKarMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)   // Dock'ta görünmez
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--demo-setup"), i + 1 < args.count {
            DemoSetup.run(statusPath: args[i + 1])
            app.run()
            return
        }
        let controller = Controller()
        controller.start()
        var director: DemoDirector?
        if let i = args.firstIndex(of: "--demo"), i + 3 < args.count {
            let cfg = args.firstIndex(of: "--demo-config").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            let d = DemoDirector(controller: controller, output: args[i + 1], status: args[i + 2], folder: args[i + 3], config: cfg)
            director = d
            Task { @MainActor in await d.run() }
        }
        withExtendedLifetime((controller, director)) {
            app.run()
        }
    }
}
