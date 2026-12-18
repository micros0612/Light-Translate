import AppKit
import ScreenCaptureKit
import Translation

final class WeakImage {
    weak var value: CGImage?
    init(_ image: CGImage) { value = image }
}

@main @MainActor enum Stress {
    static let count = Int(CommandLine.arguments[1])!
    static let menu = NSPanel(
        contentRect: NSRect(x: 12, y: 44, width: 418, height: 96),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    static let field = NSTextField(labelWithString: "")
    static let bitmap = CommandLine.arguments.contains("bitmap")
    static let large = CommandLine.arguments.contains("6k")
    static let size = large ? CGSize(width: 3008, height: 1692) : CGSize(width: 1920, height: 1080)
    static let view = RegionView(frame: CGRect(origin: .zero, size: size), scale: 2)
    static let bounds = CGRect(origin: CGPoint(x: -size.width, y: -130), size: size)
    static let target = CGRect(x: -820, y: 58, width: 418, height: 96)
    static let phrases = Examples.english
    static var input: SCContentFilter!
    static var config: SCStreamConfiguration!
    static var captures = 0, aborts = 0, confirmed = 0, translated = 0, abandoned = 0
    static var weakSources = [WeakImage](), weakFrames = [WeakImage](), weakCrops = [WeakImage]()
    static var service: Translator?
    static func nap(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }
    static func check(_ b: Bool, _ s: String) {
        if !b {
            print("FAIL", s)
            exit(4)
        }
    }
    static func mark(_ id: String) async {
        await nap(580)
        CATransaction.flush()
        let alive = [weakSources, weakFrames, weakCrops].map { $0.filter { $0.value != nil }.count }
        print("MARK", id, captures, confirmed, translated, aborts, abandoned, alive[0], alive[1], alive[2])
        do {
            await withCheckedContinuation { cont in
                DispatchQueue.global().async {
                    guard readLine() == "go" else { exit(7) }
                    cont.resume()
                }
            }
        }
    }
    // 使用自有窗口静帧作为弹出内容，放入与 Retina 显示器等大的独立画布。整屏从不读取用户桌面。
    static var inFlight = 0, returned = 0, cancelled = 0
    static var windowInk = 0
    static var empty = 0, missing = 0
    // 只在自有测试窗口中统计深色像素数，不写屏幕内容。
    static func ink(_ im: CGImage) -> Int {
        let c = CGContext(
            data: nil, width: 836, height: 192, bitsPerComponent: 8, bytesPerRow: 836,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.draw(im, in: CGRect(x: 0, y: 0, width: 836, height: 192))
        let data = c.data!.bindMemory(to: UInt8.self, capacity: 836 * 192)
        var count = 0
        for y in 25..<160 { for x in 25..<811 where data[y * 836 + x] < 100 { count += 1 } }
        return count
    }
    static func capture(_ area: CGRect) async throws -> CGImage {
        check(area == bounds, "wrong display")
        let tile: CGImage
        if bitmap {
            try await Task.sleep(nanoseconds: 3_000_000)
            let c = CGContext(
                data: nil, width: 836, height: 192, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: 836, height: 192))
            c.textPosition = CGPoint(x: 44, y: 76)
            let label = NSAttributedString(
                string: field.stringValue, attributes: [.font: NSFont.systemFont(ofSize: 46)])
            CTLineDraw(CTLineCreateWithAttributedString(label), c)
            tile = c.makeImage()!
        } else {
            inFlight += 1
            defer { inFlight -= 1 }
            do {
                tile = try await SCScreenshotManager.captureImage(contentFilter: input, configuration: config)
                returned += 1
            } catch {
                if Task.isCancelled { cancelled += 1 }
                throw error
            }
        }
        windowInk = ink(tile)
        weakSources.append(WeakImage(tile))
        let image: CGImage = autoreleasepool {
            let w = Int(size.width) * 2
            let h = Int(size.height) * 2
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(red: 0.17, green: 0.22, blue: 0.3, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(
                tile,
                in: CGRect(
                    x: (target.minX - bounds.minX) * 2, y: (bounds.maxY - target.maxY) * 2,
                    width: target.width * 2, height: target.height * 2))
            return ctx.makeImage()!
        }
        captures += 1
        weakFrames.append(WeakImage(image))
        return image
    }
    static func one(_ i: Int, confirm: Bool) async throws {
        let phrase = phrases[i % phrases.count]
        field.stringValue = phrase
        menu.displayIfNeeded()
        if large {
            CATransaction.flush()
            await nap(200)
        } else {
            await nap(65)
        }
        let src = FrozenRegion(bounds: bounds, capture: capture)
        alarm(15)
        let ready: Bool = await withCheckedContinuation { cont in
            src.whenReady { r in
                guard case .success(let image) = r else {
                    if case .failure(let e) = r {
                        print("CAPTURE_ERROR", (e as NSError).domain, (e as NSError).code)
                    }
                    cont.resume(returning: false)
                    return
                }
                view.freeze(image)
                cont.resume(returning: true)
            }
        }
        alarm(0)
        check(ready, "no snapshot")
        do {
            view.showPrompt(ready: true)
            CATransaction.flush()
            view.hideHint()
        }
        field.stringValue = ""
        menu.displayIfNeeded()
        var editor = RegionEditor(start: target.origin, limits: bounds)
        editor.drag(to: CGPoint(x: target.maxX, y: target.maxY))
        if i % 3 == 0 { view.showPrompt() }
        view.display(
            box: CGRect(
                x: target.minX - bounds.minX, y: bounds.maxY - target.maxY, width: target.width,
                height: target.height), pointer: .zero, editor: editor)
        CATransaction.flush()
        if !confirm {
            src.cancel()
            view.suspend()
            aborts += 1
            return
        }
        let task = src.take(editor.box)
        view.suspend()
        let part = try await task.value
        let b = part.bytesPerRow * part.height
        check(
            part.width == 836 && part.height == 192 && b == part.width * part.height * 4
                && b == CFDataGetLength(part.dataProvider!.data!), "extra pixels in OCR pipe")
        weakCrops.append(WeakImage(part))
        confirmed += 1
        let cropInk = ink(part)
        let read: SourceText
        do { read = try await TranslationInput.area(editor.box, task).read() } catch {
            print("MISSED", i, "initial", windowInk, "crop", cropInk, (error as? Notice)?.message ?? "other")
            if windowInk == 0 && cropInk == 0 { empty += 1 } else { missing += 1 }
            return
        }
        if i < 3 { print("INK", i, windowInk, cropInk) }
        check(read.text == phrase, "different source at \(i) lengths \(read.text.count) \(phrase.count)")
        let result = try await service!.translate(
            read.text, options: .init(provider: .apple, destination: .automatic, address: ""),
            confirmedEnglish: read.confirmedEnglish, fromRegion: true)
        check(
            result.target == .chinese
                && result.text.unicodeScalars.contains(where: { (0x4e00...0x9fff).contains($0.value) }),
            "no Chinese")
        translated += 1
    }
    static func run() async throws {
        guard
            await LanguageAvailability().status(
                from: .init(identifier: "en"), to: .init(identifier: "zh-Hans")) == .installed
        else {
            print("Install English and Simplified Chinese first.")
            exit(3)
        }
        menu.title = "Light Translate Test Fixture"
        menu.ignoresMouseEvents = true
        menu.hidesOnDeactivate = false
        menu.backgroundColor = .white
        menu.isOpaque = true
        field.frame = CGRect(x: 22, y: 33, width: 385, height: 34)
        field.textColor = .black
        field.font = .systemFont(ofSize: 23)
        menu.contentView!.addSubview(field)
        if !bitmap {
            menu.hasShadow = false
            menu.order(.below, relativeTo: 0)
            await nap(390)
            let list = try await SCShareableContent.currentProcess
            guard
                let win = list.windows.first(where: {
                    Int($0.windowID) == menu.windowNumber && $0.owningApplication?.processID == getpid()
                })
            else {
                print("No test window. Keep the display awake.")
                exit(2)
            }
            input = SCContentFilter(desktopIndependentWindow: win)
            config = SCStreamConfiguration()
            config.width = 836
            config.height = 192
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
        }
        print("SIZE", Int(bounds.width * 2), Int(bounds.height * 2), count)
        await mark("base")
        for i in 1...count {
            try await one(i, confirm: false)
            if [6, 24, 72, count].contains(i) { await mark("cancel" + String(i)) }
        }
        await nap(4700)
        await mark("cancelIdle")
        for i in 1...count {
            if (i - 1) % phrases.count == 0 { service = Translator() }
            try await one(i, confirm: true)
            if [6, 24, 72, count].contains(i) { await mark("translate" + String(i)) }
        }
        service = nil
        await nap(11600)
        await mark("translateIdle")
        for _ in 1...24 {
            let src = FrozenRegion(bounds: bounds, capture: capture)
            src.whenReady { _ in
                print("FAIL obsolete image callback")
                exit(8)
            }
            await nap(1)
            src.cancel()
            abandoned += 1
            await nap(66)
        }
        menu.orderOut(nil)
        await nap(1100)
        await mark("cancelInFlight")
        await nap(10000)
        await mark("final")
        print("INFLIGHT remaining", inFlight, "returned", returned, "cancelled w error", cancelled)
        print("MISSES blank or other", empty, missing)
        print("FINISHED", confirmed, translated, aborts, abandoned)
        check(inFlight == 0, "capture outstanding")
        check(translated == count && confirmed == count && aborts == count, "translation count")
        check(missing == 0, "nonempty recognition issue")
        check(
            weakFrames.allSatisfy { $0.value == nil } && weakCrops.allSatisfy { $0.value == nil }
                && weakSources.allSatisfy { $0.value == nil }, "image retained")
    }
    static func main() {
        guard CommandLine.arguments.count == 4, let n = Int(CommandLine.arguments[1]), (1...144).contains(n)
        else { exit(2) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                print("ERROR", type(of: error), (error as? Notice)?.message ?? "")
                exit(3)
            }
        }
        app.run()
    }
}
