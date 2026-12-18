import AppKit

// 合成画面的每个像素都带坐标，检查截图边界、行方向以及是否带出了选区外的字节。
@main @MainActor enum FreezeCheck {
    static var count = 0
    static func check(_ ok: Bool, _ name: String) {
        guard ok else { print("FAIL", name); exit(2) }
        count += 1
    }

    static func pattern(_ width: Int = 80, _ height: Int = 60, _ label: UInt8 = 11) -> CGImage {
        var pixels = Data()
        for y in 0..<height {
            for x in 0..<width { pixels.append(contentsOf: [UInt8(x), UInt8(y), label, 255]) }
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: pixels as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func geometry() throws {
        for scale in [1,2] {
            let bounds = CGRect(x: -1600, y: -200, width: 40, height: 30)
            let original = pattern(40*scale,30*scale)
            for (x,y,w,h) in [(0,0,7,8),(7,4,16,9),(34,24,6,6),(0,0,40,30)] {
                let box = CGRect(x: x-1600,y: y-200,width: w,height: h)
                let image = try FrozenRegion.crop(original, bounds: bounds, rect: box)
                check(image.width == w*scale && image.height == h*scale, "native dimensions")
                let pixels = image.dataProvider!.data! as Data
                check(image.bytesPerRow == w*scale*4 && pixels.count == w*h*scale*scale*4, "no other rows")
                check(Array(pixels.prefix(4)) == [UInt8(x*scale),UInt8(y*scale),11,255], "top left")
                check(Array(pixels.suffix(4)) == [UInt8((x+w)*scale-1),UInt8((y+h)*scale-1),11,255], "bottom right")
            }
            for bad in [CGRect.zero, bounds.offsetBy(dx: -1,dy: 0), bounds.offsetBy(dx: 0,dy: 1)] {
                check((try? FrozenRegion.crop(original, bounds: bounds, rect: bad)) == nil, "empty or off display")
            }
        }
    }

    // 控制系统返回截图的时点，不读桌面、不修改全局权限。
    @MainActor final class Gate {
        var saved: CheckedContinuation<CGImage,Error>?
        var calls = 0
        func load(_ area: CGRect) async throws -> CGImage {
            calls += 1
            return try await withCheckedThrowingContinuation { saved = $0 }
        }
        func wait() async {
            for _ in 0..<1000 {
                if saved != nil { return }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            check(false,"missing request")
        }
        func resume(_ image: CGImage) {
            saved?.resume(returning: image)
            saved = nil
        }
    }

    static func ordering() async throws {
        let b = CGRect(x: -25,y: 8,width: 40,height: 30)
        let r = CGRect(x: -22,y: 20,width: 14,height: 9)
        let f = Gate()
        let held = FrozenRegion(bounds:b,capture:f.load)
        var updates = 0
        held.whenReady { _ in updates += 1 }
        await f.wait()
        let pending = held.take(r)
        f.resume(pattern())
        let part = try await pending.value
        let bytes = part.dataProvider!.data! as Data
        check(Array(bytes.prefix(4)) == [6,24,11,255] && updates == 0, "confirm before callback")
        check(f.calls == 1,"confirmation never re-captures")
        do { _ = try await held.take(r).value; check(false,"repeated confirm") }
        catch is CancellationError { check(true,"single consumer") }

        let old = Gate(), current = Gate()
        let a = FrozenRegion(bounds:b,capture:old.load)
        a.whenReady { _ in updates += 100 }
        await old.wait()
        a.cancel()
        let next = FrozenRegion(bounds:b,capture:current.load)
        next.whenReady { _ in updates += 10 }
        next.whenReady { _ in updates += 1 }
        await current.wait()
        current.resume(pattern(80,60,42))
        old.resume(pattern())
        try await Task.sleep(nanoseconds: 60_000_000)
        check(updates == 1, "stale task and superseded paint ignored")
        let second = try await next.take(r).value
        check((second.dataProvider!.data! as Data)[2] == 42, "new frozen frame wins")
        check(current.calls == 1 && old.calls == 1, "one frame per interaction")
        let failed = FrozenRegion(bounds:b) { _ in throw Notice("capture denied") }
        do { _ = try await failed.take(r).value; check(false,"unexpected live fallback") }
        catch let error as Notice { check(error.message == "capture denied", "surface capture error") }
    }
    static func release() async throws {
        let bounds = CGRect(x:0,y:0,width:40,height:30)
        let view = RegionView(frame: bounds,scale:2)
        let f = Gate()
        let shot = FrozenRegion(bounds:bounds,capture:f.load)
        weak var original:CGImage?
        shot.whenReady { result in
            if case .success(let image) = result {
                view.freeze(image)
                original = image
            }
        }
        await f.wait()
        f.resume(pattern())
        try await Task.sleep(nanoseconds: 40_000_000)
        check(original != nil,"frame present")
        let piece = try await shot.take(CGRect(x:2,y:2,width:14,height:12)).value
        view.suspend()
        CATransaction.flush()
        try await Task.sleep(nanoseconds: 80_000_000)
        withExtendedLifetime(piece) { check(original == nil,"crop does not retain full display") }
        let g = Gate()
        let cancelled = FrozenRegion(bounds:bounds,capture:g.load)
        cancelled.whenReady { result in
            if case .success(let image) = result {
                view.freeze(image)
                original = image
            }
        }
        await g.wait()
        g.resume(pattern())
        try await Task.sleep(nanoseconds: 40_000_000)
        check(original != nil,"second frame present")
        cancelled.cancel()
        view.suspend()
        CATransaction.flush()
        try await Task.sleep(nanoseconds: 80_000_000)
        check(original == nil,"cancel clears cached window")
    }

    static func prompt() {
        let previous = UserDefaults.standard.volatileDomain(forName:UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(previous,forName:UserDefaults.argumentDomain) }
        for scale: CGFloat in [1, 2] {
            for width: CGFloat in [320, 1440] {
                let frame = CGRect(x:0,y:0,width:width,height:768)
                let view = RegionView(frame:frame,scale:scale)
                for chinese in [true,false] {
                    UserDefaults.standard.setVolatileDomain(["uiChinese":chinese],forName:UserDefaults.argumentDomain)
                    view.showPrompt(ready:true)
                    let card = view.layer!.sublayers!.last!
                    let labels = card.sublayers!.compactMap { ($0 as? CATextLayer)?.string as? String }
                    check(labels.contains(chinese ? "左拖选字" : "Left-drag for text") &&
                          labels.contains(chinese ? "右拖截图" : "Right-drag to capture"),"both gestures")
                    check(frame.contains(card.frame) && !card.isHidden,"fits display")
                    let count = view.layer!.sublayers!.count
                    for _ in 0..<40 { view.hideHint(); view.showPrompt(ready:true) }
                    check(view.layer!.sublayers!.last === card && !card.isHidden,"reuse prompt")
                    view.showPrompt()
                    let drag = view.layer!.sublayers!.last!
                    check(card.superlayer == nil && frame.contains(drag.frame),"replace prompt")
                    view.suspend()
                    check(drag.isHidden && view.layer!.sublayers!.count == count,"dismiss prompt")
                }
            }
        }
    }

    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        prompt()
        try geometry()
        try await ordering()
        try await release()
        for label in ["Bonjour Monsieur","Guten Tag","Nuevo Archivo","中文菜单","Copy","New document with text."] {
            check(!Translator.ambiguousMenu(label),"preserve language of "+label)
        }
        for role in ["AXButton","AXPopUpButton","AXMenuButton","AXMenuItem","AXMenuBarItem"] {
            var info = AccessibleText.SelectionInfo()
            info.note(role,atPointer:false)
            check(!info.overControl, "ignore focused control away from pointer "+role)
            info.note("AXStaticText",atPointer:true)
            info.note(role,atPointer:true)
            info.note("AXGroup",atPointer:true)
            check(info.overControl, "protect button or parent "+role)
        }
        for role in ["AXTextArea","AXTextField","AXStaticText","AXWebArea","AXDocument","AXGroup"] {
            var info = AccessibleText.SelectionInfo()
            info.note(role,atPointer:true)
            check(!info.overControl, "preserve text selection "+role)
        }
        check(Translator.keyboardContext("Press Escape") == "Press the Escape key", "keyboard action")
        check(Translator.keyboardContext("Trigger Caps Lock (⇪)") == "Trigger the Caps Lock key (⇪)", "symbol")
        check(Translator.keyboardContext("Escape from the room") == "Escape from the room", "ordinary verb")
        check(Translator.keyboardContext("Press Return to start") == "Press Return to start", "full sentence")
        print("PASS FreezeCheck",count)
    }
}
