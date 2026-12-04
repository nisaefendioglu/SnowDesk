import AppKit
import ScreenCaptureKit
import AVFoundation
import Carbon

// MARK: - Finder'ı AppleScript ile yönetmek (klasör aç, taşı, kapat)

@MainActor
final class FinderControl {
    private let script: NSAppleScript

    init() {
        let src = """
        property wid : 0
        on openfolder(p, x1, y1, x2, y2)
            set f to (POSIX file p) as alias
            tell application "Finder"
                activate
                open f
                delay 0.8
                set wid to id of front window
                set current view of window id wid to icon view
                set bounds of window id wid to {x1, y1, x2, y2}
            end tell
            return wid
        end openfolder
        on moveto(x1, y1, x2, y2)
            tell application "Finder" to set bounds of window id wid to {x1, y1, x2, y2}
        end moveto
        on closefolder()
            tell application "Finder" to close window id wid
        end closefolder
        property hiddenIDs : {}
        on hideothers(n)
            set hiddenIDs to {}
            tell application "Finder"
                set ids to id of every Finder window
                repeat with i in ids
                    try
                        set w to window id i
                        if name of w is not n and collapsed of w is false then
                            set end of hiddenIDs to (contents of i)
                            set collapsed of w to true
                        end if
                    end try
                end repeat
            end tell
        end hideothers
        on restoreothers()
            tell application "Finder"
                repeat with i in hiddenIDs
                    try
                        set collapsed of window id i to false
                    end try
                end repeat
            end tell
            set hiddenIDs to {}
        end restoreothers
        on ping()
            tell application "Finder" to return name of startup disk
        end ping
        """
        script = NSAppleScript(source: src)!
        var err: NSDictionary?
        script.compileAndReturnError(&err)
    }

    private func call(_ name: String, _ args: [NSAppleEventDescriptor]) throws {
        let list = NSAppleEventDescriptor.list()
        for (i, a) in args.enumerated() { list.insert(a, at: i + 1) }
        let target = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
        let ev = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                                        eventID: AEEventID(kASSubroutineEvent),
                                        targetDescriptor: target,
                                        returnID: AEReturnID(kAutoGenerateReturnID),
                                        transactionID: AETransactionID(kAnyTransactionID))
        ev.setDescriptor(NSAppleEventDescriptor(string: name), forKeyword: AEKeyword(keyASSubroutineName))
        ev.setDescriptor(list, forKeyword: AEKeyword(keyDirectObject))
        var err: NSDictionary?
        script.executeAppleEvent(ev, error: &err)
        if let err {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? -1
            let msg = (err[NSAppleScript.errorMessage] as? String) ?? "\(err)"
            throw NSError(domain: "Finder", code: code, userInfo: [NSLocalizedDescriptionKey: "\(code) \(msg)"])
        }
    }

    private func n(_ v: CGFloat) -> NSAppleEventDescriptor { NSAppleEventDescriptor(int32: Int32(v.rounded())) }

    func open(path: String, rect: CGRect) throws {
        try call("openfolder", [NSAppleEventDescriptor(string: path), n(rect.minX), n(rect.minY), n(rect.maxX), n(rect.maxY)])
    }
    func move(_ rect: CGRect) throws {
        try call("moveto", [n(rect.minX), n(rect.minY), n(rect.maxX), n(rect.maxY)])
    }
    func close() throws { try call("closefolder", []) }
    func hideOthers(except name: String) throws { try call("hideothers", [NSAppleEventDescriptor(string: name)]) }
    func restoreOthers() throws { try call("restoreothers", []) }
    func ping() throws { try call("ping", []) }
}

// MARK: - Ekran kaydı (ScreenCaptureKit → H.264)

final class ScreenRecorder: NSObject, SCStreamOutput, @unchecked Sendable {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private var stream: SCStream?
    private var started = false
    private(set) var frames = 0
    let q = DispatchQueue(label: "kar.recorder")

    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 45_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 60,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        super.init()
    }

    static func start(crop: CGRect, scale: CGFloat, url: URL) async throws -> ScreenRecorder {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw NSError(domain: "Kayit", code: 1, userInfo: [NSLocalizedDescriptionKey: "ekran bulunamadı"])
        }
        // Masaüstü simgeleri (kişisel dosyalar) kayda girmesin.
        let hide = content.windows.filter { $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.windowLayer != 0 }
        let filter = SCContentFilter(display: display, excludingWindows: hide)
        let w = Int(crop.width * scale) & ~1
        let h = Int(crop.height * scale) & ~1
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = crop
        cfg.width = w
        cfg.height = h
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        cfg.showsCursor = false
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 8
        try? FileManager.default.removeItem(at: url)
        let r = try ScreenRecorder(url: url, width: w, height: h)
        let s = SCStream(filter: filter, configuration: cfg, delegate: nil)
        try s.addStreamOutput(r, type: .screen, sampleHandlerQueue: r.q)
        try await s.startCapture()
        r.stream = s
        return r
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid else { return }
        guard let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = atts.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        if !started {
            writer.startWriting()
            writer.startSession(atSourceTime: sb.presentationTimeStamp)
            started = true
        }
        if input.isReadyForMoreMediaData {
            input.append(sb)
            frames += 1
        }
    }

    func stop() async {
        try? await stream?.stopCapture()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in q.async { c.resume() } }
        guard started else { return }
        input.markAsFinished()
        await writer.finishWriting()
    }
}

// MARK: - İzin hazırlığı: --demo-setup <durum.txt>

@MainActor
enum DemoSetup {
    static func run(statusPath: String) {
        var lines: [String] = []
        let screen = CGPreflightScreenCaptureAccess()
        lines.append("ekran_kaydi_onceden=\(screen)")
        if !screen { lines.append("ekran_kaydi_istendi=\(CGRequestScreenCaptureAccess())") }
        do {
            try FinderControl().ping()
            lines.append("finder=ok")
        } catch {
            lines.append("finder=HATA \(error.localizedDescription)")
        }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: statusPath, atomically: true, encoding: .utf8)
        after(45) { NSApp.terminate(nil) }
    }
}

// MARK: - Demo zamanlaması (JSON ile değiştirilebilir, yeniden derlemeden)

struct DemoTimeline: Codable {
    var preroll: Double = 3.0        // kayıttan önce hızlı birikme süresi
    var boost: Double = 25           // birikme hızı çarpanı
    var accumulateUntil: Double = 1.6
    var shakeStart: Double = 1.6
    var shakeDuration: Double = 1.8
    var snowmanAt: Double = 3.6
    var closeAt: Double = 4.3
    var zeroAt: Double = 5.5
    var endAt: Double = 10.0

    static func load(_ path: String?) -> DemoTimeline {
        guard let path, let d = FileManager.default.contents(atPath: path),
              let t = try? JSONDecoder().decode(DemoTimeline.self, from: d) else { return DemoTimeline() }
        return t
    }
}

// MARK: - Demo çekimi: --demo <video.mp4> <durum.txt> <klasör>

@MainActor
final class DemoDirector {
    private let c: Controller
    private let out: URL
    private let statusPath: String
    private let folder: String
    private var log: [String] = []
    private let t0 = Date()
    private let tl: DemoTimeline

    init(controller: Controller, output: String, status: String, folder: String, config: String? = nil) {
        tl = DemoTimeline.load(config)
        c = controller
        out = URL(fileURLWithPath: output)
        statusPath = status
        self.folder = folder
    }

    private func note(_ s: String) {
        log.append(String(format: "%6.2f ", -t0.timeIntervalSinceNow) + s)
        try? (log.joined(separator: "\n") + "\n").write(toFile: statusPath, atomically: true, encoding: .utf8)
    }

    private func wait(_ s: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, s) * 1_000_000_000))
    }

    private func quit() {
        after(0.5) { NSApp.terminate(nil) }
    }

    func run() async {
        note("demo basladi")
        guard CGPreflightScreenCaptureAccess() else {
            note("HATA: ekran kaydi izni yok")
            quit(); return
        }
        guard let screen = NSScreen.screens.first else { quit(); return }
        let sf = screen.frame
        let W = sf.width, H = sf.height
        let cropW = (H * 9 / 16).rounded(.down)
        let crop = CGRect(x: W - cropW, y: 0, width: cropW, height: H)   // sol üst orijinli

        // Kardan adam ve saat şeridin altına
        c.snowmanPanel.setFrameOrigin(NSPoint(x: sf.maxX - Snowman.size.width - 22, y: sf.minY))
        c.clockPanel.setFrameOrigin(NSPoint(x: sf.minX + crop.minX + 16, y: sf.minY + 34))
        c.syncSnowmanPosition()
        c.fireworks.focus = CGRect(x: crop.minX, y: 0, width: cropW, height: H)

        // Klasör penceresi şeridin ortasında
        let win = CGRect(x: crop.minX + (cropW - 440) / 2, y: 300, width: 440, height: 320)
        let fc = FinderControl()
        do {
            try fc.open(path: folder, rect: win)
            note("klasor acildi")
        } catch {
            note("HATA finder: \(error.localizedDescription)")
            quit(); return
        }
        do { try fc.hideOthers(except: (folder as NSString).lastPathComponent) } catch { note("gizleme hatasi \(error.localizedDescription)") }
        await wait(1.0)
        c.prepareDemo()
        // kayıttan önce hızlı birikme (pencere ve kardan adamın kafası)
        c.scene.boost = CGFloat(tl.boost)
        await wait(tl.preroll)

        let rec: ScreenRecorder
        do {
            rec = try await ScreenRecorder.start(crop: crop, scale: screen.backingScaleFactor, url: out)
        } catch {
            note("HATA kayit: \(error.localizedDescription)")
            try? fc.restoreOthers()
            quit(); return
        }
        let start = Date()
        func at(_ t: Double) async { await wait(t + start.timeIntervalSinceNow) }

        c.clock.setTarget(Date().addingTimeInterval(tl.zeroAt))
        let fwDuration = max(2, tl.endAt - tl.zeroAt)
        c.clock.onZero = { [weak c] in c?.fireworks.start(duration: fwDuration) }
        note("kayit basladi")

        await at(tl.accumulateUntil); c.scene.boost = 1
        await at(tl.shakeStart); note("sallama"); await shake(fc, win, tl.shakeDuration)
        // kardan adamın kafasında kar yavaşça birikir, sonra silkelenir
        await at(max(0, tl.snowmanAt - 1.0))
        let base = c.snowman.headSnow
        for k in 1...10 {
            c.snowman.setSnow(base + (8 - base) * CGFloat(k) / 10)
            await wait(0.08)
        }
        await at(tl.snowmanAt)
        c.snowman.shake(); note("kardan adam silkelendi")
        await at(tl.closeAt)
        do { try fc.close(); note("pencere kapandi") } catch { note("kapatma hatasi \(error.localizedDescription)") }
        await at(tl.endAt)
        await rec.stop()
        note("BITTI kare=\(rec.frames)")
        try? fc.restoreOthers()
        quit()
    }

    private func shake(_ fc: FinderControl, _ rect: CGRect, _ duration: Double) async {
        let s = Date()
        while true {
            let t = -s.timeIntervalSinceNow
            if t > duration { break }
            let env = sin(.pi * min(1, t / duration))
            let x = rect.minX + 58 * env * sin(2 * .pi * 3.3 * t)
            try? fc.move(CGRect(x: x, y: rect.minY, width: rect.width, height: rect.height))
            await wait(1.0 / 45)
        }
        try? fc.move(rect)
    }
}
