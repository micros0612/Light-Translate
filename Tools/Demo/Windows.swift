import AppKit
import ImageIO
import ScreenCaptureKit
import Translation

// 只从隔离的自有窗口读取像素。用同一版设置页、选框、译文面板与真实本机翻译。
@main @MainActor enum Windows {
    static func delay(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }
    static func save(_ image: CGImage, _ name: String) {
        let file = URL(fileURLWithPath: "cache/ui/" + name + ".png")
        let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, image, nil)
        precondition(CGImageDestinationFinalize(dst))
        print(name, image.width, image.height)
    }
    static func capture(_ window: NSWindow, _ name: String) async throws {
        window.ignoresMouseEvents = true
        window.displayIfNeeded()
        await delay(360)
        let mine = try await SCShareableContent.currentProcess
        guard window.isVisible,
            let own = mine.windows.first(where: {
                Int($0.windowID) == window.windowNumber && $0.owningApplication?.processID == getpid()
            })
        else {
            print("no own window", name)
            exit(3)
        }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        let c = SCStreamConfiguration()
        c.showsCursor = false
        c.ignoreShadowsSingleWindow = true
        c.shouldBeOpaque = false
        c.width = Int(own.frame.width * 2)
        c.height = Int(own.frame.height * 2)
        let cg = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c)
        save(cg, name)
    }
    static func run() async throws {
        UserDefaults.standard.register(defaults: ["uiChinese": false, "solidPanel": true])
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.applicationIconImage = NSImage(contentsOfFile: "icon.icns")!
        let t = Translator()
        guard
            await LanguageAvailability().status(
                from: .init(identifier: "en"), to: .init(identifier: "zh-Hans")) == .installed
        else {
            print("Install English and Simplified Chinese in Apple Translation first.")
            exit(4)
        }
        for (n, s) in [
            ("item", "Save Changes"), ("word", "sunrise"), ("line", "The first light touches the lake."),
            ("poster", "Follow the trail to the lake."),
        ] {
            let a = try await t.translate(
                s, options: .init(provider: .apple, destination: .automatic, address: ""),
                confirmedEnglish: true)
            guard a.target == .chinese,
                a.text.unicodeScalars.contains(where: { (0x4e00...0x9fff).contains($0.value) })
            else { exit(6) }
            let panel = ResultPanel()
            panel.show(at: CGRect(x: 180, y: 165, width: 5, height: 10), source: s, answer: a, engine: .apple)
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.title == "Light Translate Result" })
            else {
                print("panel missing")
                exit(5)
            }
            try await capture(w, n)
            panel.hide()
        }
        let boardState = SettingsState()
        boardState.options = .init(provider: .apple, destination: .automatic, address: "")
        boardState.accessible = true
        boardState.screen = true
        boardState.listening = true
        boardState.chinese = false
        boardState.triggerKey = .fn
        boardState.solid = true
        let board = SettingsBoard(state: boardState)
        let prefs = NSWindow(
            contentRect: board.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        prefs.titleVisibility = .hidden
        prefs.titlebarAppearsTransparent = true
        prefs.contentView = board
        prefs.center()
        prefs.isReleasedWhenClosed = false
        prefs.ignoresMouseEvents = true
        prefs.orderFrontRegardless()
        await delay(380)
        board.sync()
        try await capture(prefs, "settings")
        prefs.orderOut(nil)
        let b = CGRect(x: 0, y: 0, width: 780, height: 416)
        let win = QuietPanel()
        win.setFrame(CGRect(x: 112, y: 136, width: b.width, height: b.height), display: false)
        let view = RegionView(frame: b, scale: 2)
        win.contentView = view
        win.ignoresMouseEvents = true
        view.showPrompt(ready: true)
        win.orderFrontRegardless()
        try await capture(win, "frozen")
        let rect = CGRect(x: 92, y: 103, width: 596, height: 80)
        var editor = RegionEditor(start: rect.origin, limits: b)
        editor.box = rect
        view.display(
            box: CGRect(x: rect.minX, y: b.height - rect.maxY, width: rect.width, height: rect.height),
            pointer: .zero, editor: editor)
        win.orderFrontRegardless()
        try await capture(win, "region")
        let item = CGRect(x: 102, y: 151, width: 284, height: 56)
        editor = RegionEditor(start: item.origin, limits: b)
        editor.box = item
        view.display(
            box: CGRect(x: item.minX, y: b.height - item.maxY, width: item.width, height: item.height),
            pointer: .zero, editor: editor)
        try await capture(win, "menuArea")
        win.orderOut(nil)
    }
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                print("capture error", type(of: error), (error as NSError).code)
                exit(2)
            }
        }
        app.run()
    }
}
