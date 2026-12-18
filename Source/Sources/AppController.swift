import AppKit
import SwiftUI

private struct NeedsRegion: Error {
    let pid: pid_t
}

enum TranslationInput {
    case selection(CGPoint, pid_t)
    case area(CGRect, Task<CGImage, Error>)
    case manual(String)

    var isRegion: Bool {
        if case .area = self { return true }
        return false
    }

    // 不在主线程发 AX 消息或运行 Vision。屏幕仅在用户触发时单次读取。
    func read() async throws -> SourceText {
        switch self {
        case .manual(let text): return SourceText(text)
        case .selection(let point, let pid):
            // 给网页正文留出提交鼠标抬起后最终选区的时间，避免仍取到拖动中的旧范围。
            let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let web = bundle == "com.apple.mail" || bundle == AccessibleText.codexID || bundle == AccessibleText.edgeID
            try await Task.sleep(nanoseconds: web ? 35_000_000 : 6_000_000)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw CancellationError() }
            if let text = try await AccessibleText.selection(at:point,pid:pid) { return SourceText(text) }
            // Edge 已在两种手势共用的选区入口做过有限重试。
            if bundle == AccessibleText.edgeID { throw NeedsRegion(pid:pid) }
            // 消息控件有时在鼠标抬起后才提交选区，失败时只再查一次。
            try await Task.sleep(nanoseconds: 44_000_000)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw CancellationError() }
            if let text = try await AccessibleText.selection(at:point,pid:pid) { return SourceText(text) }
            if let text = await WeChatSelection.copy(from:pid) { return SourceText(text) }
            throw NeedsRegion(pid:pid)
        case .area(let rect, let crop):
            let image = try await withTaskCancellationHandler {
                try await crop.value
            } onCancel: { crop.cancel() }
            try Task.checkCancellation()
            return try await ScreenText.recognizeLive(image, bounds: rect)
        }
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = SettingsState()
    let trigger = GlobalTrigger()
    private var cachedPanel: ResultPanel?
    private var recycle: DispatchWorkItem?
    // 纯监听不创建浮窗和朗读控件。短时间连续翻译时复用布局和会话。
    var panel: ResultPanel {
        if let cachedPanel { return cachedPanel }
        let panel = ResultPanel()
        panel.close = { [weak self] in self?.closePanel() }
        panel.configure = { [weak self] in
            self?.state.tab = .services
            self?.openSettings()
        }
        panel.selectRegion = { [weak self] in self?.frameRegion() }
        cachedPanel = panel
        return panel
    }
    private let outline = SelectionOutline()
    private var frozen: FrozenRegion?
    private var translator = Translator()
    private var work: Task<Void, Never>?
    private var progress: Task<Void, Error>?
    private var probe: Task<Void, Never>?
    private var usedSelection = false
    private var overControl = false
    private var currentSource = ""
    private var attemptedPreparation = false
    private var statusItem: NSStatusItem!
    private var pauseItem: NSMenuItem!
    private var localMonitor: Any?
    private(set) var preferences: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        state.refresh = { [weak self] in self?.refresh() }
        state.changed = { [weak self] in
            self?.closePanel()
            self?.translator = Translator()
            self?.refresh()
        }
        state.appearanceChanged = { [weak self] in
            guard let self else { return }
            self.closePanel()
            self.cachedPanel = nil
            self.configureMenu()
            self.preferences?.title = L("Light Translate Settings", "轻译设置")
            self.refresh()
        }
        state.translate = { [weak self] text in
            let point = ScreenSpace.flip(NSEvent.mouseLocation)
            self?.run(.manual(text), at: CGRect(origin: point, size: .zero))
        }
        trigger.reachedHold = { [weak self] point in
            guard let self else { return }
            self.closePanel()
            if self.trigger.gesture.allowRegion { self.prepareRegion(at: point, mode: .hold) }
            self.probeSelection(at:point)
        }
        trigger.interruptHold = { [weak self] in self?.stopProbe() }
        trigger.readSelection = { [weak self] point in self?.probeSelection(at:point) }
        trigger.selected = { [weak self] point in
            guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            self?.run(.selection(point,pid),at:CGRect(origin:point,size:.zero))
        }
        trigger.beginRegion = { [weak self] point in self?.prepareRegion(at: point, mode: .drag) }
        trigger.promptRegion = { [weak self] point in self?.prepareRegion(at: point, mode: .prompt) }
        // 休眠、切换会话或切换桌面时撤掉定格图，避免把原桌面的内容带到另一空间。
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(endInteraction), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(endInteraction),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        trigger.showSelection = { [weak self] rect, bar in
            guard let self else { return }
            guard let rect else { self.clearRegion(); return }
            self.paintRegion(.box(rect, bar))
        }
        trigger.translateRegion = { [weak self] rect in
            guard let self, let frozen = self.frozen else { return }
            let crop = frozen.take(rect)
            self.clearRegion()
            OCRService.shared.prime()
            self.run(.area(rect, crop), at: rect)
        }
        trigger.dismiss = { [weak self] in self?.closePanel() }
        trigger.contains = { [weak self] point in
            guard let panel = self?.cachedPanel else { return false }
            return panel.isVisible && panel.frame.contains(ScreenSpace.flip(point))
        }
        refresh()
        if !state.listening || !UserDefaults.standard.bool(forKey: "welcomed") { openSettings() }
    }

    private enum RegionMode {
        case hold, drag, prompt, box(CGRect, CGRect?)
    }

    private func clearRegion() {
        trigger.gesture.frozenReady = false
        frozen?.cancel()
        frozen = nil
        outline.show(nil)
    }

    private func prepareRegion(at point: CGPoint, mode: RegionMode) {
        guard let screen = ScreenSpace.display(at: point) else { trigger.cancelGesture(); return }
        let bounds = ScreenSpace.flip(screen.frame)
        if case .hold = mode { clearRegion() }
        // 菜单栏直接框选，或事件已过门槛但定时器还未执行时，就在入口提交唯一一次取帧。
        if frozen == nil { frozen = FrozenRegion(bounds: bounds) }
        guard frozen?.bounds == bounds else { trigger.cancelGesture(); return }
        paintRegion(mode)
    }

    private func paintRegion(_ mode: RegionMode) {
        guard let frozen else { return }
        frozen.whenReady { [weak self, weak frozen] result in
            guard let self, let frozen, self.frozen === frozen else { return }
            guard self.trigger.isAtOrigin else { self.trigger.cancelGesture(); return }
            if case .hold = mode {
                guard !self.usedSelection, !self.trigger.displaying, case .success = result else { return }
            }
            switch result {
            case .success(let image):
                self.outline.freeze(image, in: frozen.bounds)
                switch mode {
                case .hold:
                    self.trigger.gesture.frozenReady = true
                    self.outline.showReady(overControl: self.overControl)
                case .drag: self.outline.beginDrag()
                case .prompt: self.outline.arm(at: CGPoint(x: frozen.bounds.midX, y: frozen.bounds.midY))
                case .box(let rect, let bar):
                    self.outline.pointer = self.trigger.dragPoint
                    self.outline.show(rect, toolbar: bar)
                }
            case .failure(let error):
                self.trigger.cancelGesture()
                let reason = (error as? Notice)?.message ?? L("Could not freeze the display. Try again.", "未能定格画面，请重试。")
                self.panel.show(at: CGRect(origin: ScreenSpace.flip(NSEvent.mouseLocation), size: .zero),
                                source: "", answer: nil, error: reason, engine: self.state.options.provider)
                self.trigger.displaying = true
            }
        }
    }

    // 达到门槛只查用户选中的文字。有选区立即翻译，无选区时保留定格等待拖动。
    private func probeSelection(at point: CGPoint) {
        stopProbe()
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        trigger.resolving = true
        probe = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    self.probe = nil
                    self.trigger.resolving = false
                }
            }
            let info = try? await AccessibleText.selectionInfo(at:point,pid:pid)
            guard !Task.isCancelled, let info,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            guard let text = info.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                // 截图和选区查询并发完成。先拿到截图时，仅为仍在等待的本次长按更新鼠标接收窗口。
                if info.overControl && self.trigger.gesture.waitingForHold {
                    self.overControl = true
                    if self.trigger.gesture.frozenReady { self.outline.showReady(overControl:true) }
                }
                return
            }
            self.usedSelection = true
            self.trigger.gesture.frozenReady = false
            self.outline.show(nil)
            self.run(.manual(text), at: CGRect(origin: point, size: .zero))
        }
    }

    private func stopProbe() {
        probe?.cancel()
        probe = nil
        trigger.resolving = false
        usedSelection = false
        overControl = false
    }

    private func configureMenu() {
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
        let menu = NSMenu()
        let settings = menu.addItem(withTitle: L("Settings…", "轻译设置…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(withTitle: L("Translate Text…", "手动翻译…"), action: #selector(manual), keyEquivalent: "t").target = self
        let captureItem = menu.addItem(withTitle: L("Translate Region…", "框选翻译…"), action: #selector(frameRegion), keyEquivalent: "")
        captureItem.target = self
        let compatibility = menu.addItem(withTitle:L("Use Temporary Copy in WeChat This Session","本次运行允许微信临时复制"),action:#selector(toggleWeChatCopy(_:)),keyEquivalent:"")
        compatibility.target = self
        compatibility.state = WeChatSelection.enabled ? .on : .off
        compatibility.toolTip = L("If WeChat does not expose a selection, try Copy and restore the clipboard. Clipboard managers may retain the text.","仅在微信未提供选区时尝试复制并还原。剪贴板管理器可能保留复制内容。")
        menu.addItem(.separator())
        pauseItem = menu.addItem(withTitle: L("Pause", "暂停翻译"), action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit Light Translate", "退出轻译"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        if preferences != nil { configureEditMenu() }
    }

    // 首次打开设置再创建编辑菜单，保留输入框的标准快捷键。
    private func configureEditMenu() {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: L("Close Window", "关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: L("Quit Light Translate", "退出轻译"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: LanguageUI.name, action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: L("Edit", "编辑"))
        edit.addItem(withTitle: L("Undo", "撤销"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("Cut", "剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copy", "复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Paste", "粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Select All", "全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: L("Edit", "编辑"), action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
    }

    private func refresh() {
        state.accessible = AXIsProcessTrusted()
        state.screen = CGPreflightScreenCaptureAccess()
        if state.paused || !state.accessible { trigger.stop() }
        if trigger.gesture.key != state.triggerKey {
            trigger.cancelGesture()
            trigger.gesture.key = state.triggerKey
        }
        if frozen != nil && !(state.region && state.screen) { trigger.cancelGesture() }
        trigger.gesture.allowRegion = state.region && state.screen
        state.listening = !state.paused && state.accessible && trigger.start()
        // 旧版的预热记录不适用于已更新的识别助手。每次升级仅在启用框选后成功准备一次。
        if state.region && state.screen && state.listening && !attemptedPreparation,
           let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           UserDefaults.standard.string(forKey: "preparedOCRVersion") != version {
            attemptedPreparation = true
            state.preparingOCR = true
            Task {
                let prepared = await Task.detached(priority: .utility) { ScreenText.prepareRecognition() }.value
                state.preparingOCR = false
                (preferences?.contentView as? SettingsBoard)?.sync()
                if prepared { UserDefaults.standard.set(version, forKey: "preparedOCRVersion") }
            }
        }
        (preferences?.contentView as? SettingsBoard)?.sync()
        pauseItem.title = state.paused ? L("Resume", "继续翻译") : L("Pause", "暂停翻译")
        let icon = state.paused ? "pause.circle" : "character.bubble"
        statusItem.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: LanguageUI.name)
        statusItem.button?.toolTip = LanguageUI.name + " (" + state.options.provider.title + ")"
    }

    @objc private func endInteraction() {
        closePanel()
        trigger.cancelGesture()
    }

    @objc private func toggleWeChatCopy(_ item: NSMenuItem) {
        WeChatSelection.enabled.toggle()
        item.state = WeChatSelection.enabled ? .on : .off
    }

    @objc private func frameRegion() {
        guard state.listening, state.region, state.screen else {
            state.tab = .access
            openSettings()
            return
        }
        let point = ScreenSpace.flip(NSEvent.mouseLocation)
        clearRegion()
        trigger.arm(at: point)
    }

    @objc private func togglePause() {
        closePanel()
        state.paused.toggle()
        refresh()
    }

    @objc private func manual() {
        state.tab = .manual
        openSettings()
    }

    @objc func openSettings() {
        closePanel()
        if preferences == nil {
            configureEditMenu()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 764, height: 578),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = L("Light Translate Settings", "轻译设置")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.contentView = SettingsBoard(state: state)
            window.delegate = self
            window.center()
            preferences = window
        }
        refresh()
        preferences?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // 非激活选框借用键盘焦点时，后台的设置页无需再次检测两项系统权限。
        if preferences?.isKeyWindow == true && trigger.gesture.editor == nil {
            refresh()
            if state.tab == .services || (state.tab == .access && state.options.provider == .apple) {
                state.checkLanguages()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        closePanel()
        preferences = nil
        UserDefaults.standard.set(true, forKey: "welcomed")
    }

    func closePanel() {
        hideResult()
        guard cachedPanel != nil, recycle == nil else { return }
        // 只在结束使用后安排一次释放，新请求直接复用当前面板和会话。
        let item = DispatchWorkItem { [weak self] in
            self?.cachedPanel = nil
            self?.translator = Translator()
            self?.recycle = nil
        }
        recycle = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: item)
    }

    private func hideResult(replacing: Bool = false) {
        // 引擎可能还在排队，不能等请求返回才撤销等待提示。
        progress?.cancel()
        progress = nil
        work?.cancel()
        work = nil
        currentSource = ""
        if let monitor = localMonitor { NSEvent.removeMonitor(monitor); localMonitor = nil }
        if !replacing { trigger.displaying = false }
        if let cachedPanel, cachedPanel.isVisible { cachedPanel.hide() }
    }

    func run(_ input: TranslationInput, at anchor: CGRect) {
        let started = ProcessInfo.processInfo.systemUptime
        hideResult(replacing:true)
        recycle?.cancel()
        recycle = nil
        trigger.displaying = true
        if !trigger.running {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
                if event.type == .keyDown && event.keyCode == 53 { self?.closePanel(); return nil }
                if event.type == .leftMouseDown && self?.cachedPanel?.frame.contains(NSEvent.mouseLocation) != true {
                    self?.closePanel()
                }
                return event
            }
        }
        let options = state.options
        let service = translator
        work = Task { @MainActor in
            guard !Task.isCancelled else { return }
            // 让本地缓存和快速返回直接显示结果，慢请求才先显示等待状态。
            let pending = Task { @MainActor in
                try await Task.sleep(nanoseconds: 140_000_000)
                try Task.checkCancellation()
                guard trigger.isAtOrigin else { closePanel(); return }
                panel.show(at: anchor, source: currentSource, answer: nil, engine: options.provider)
            }
            progress = pending
            defer { pending.cancel() }
            do {
                let inputText = try await input.read()
                let source = inputText.text.trimmingCharacters(in: .whitespacesAndNewlines)
                try Task.checkCancellation()
                guard trigger.isAtOrigin else { closePanel(); return }
                guard !source.isEmpty else { throw Notice(L("Select some text first.", "没有读到文字，请先选中一段文字。")) }
                currentSource = source
                let answer: TranslationResult
                if cachedPanel == nil {
                    // 确认有文字后才构建首个浮窗，后台翻译无需等界面初始化。
                    async let translated = service.translate(source, options: options, confirmedEnglish: inputText.confirmedEnglish, fromRegion: input.isRegion)
                    _ = panel
                    answer = try await translated
                } else {
                    answer = try await service.translate(source, options: options, confirmedEnglish: inputText.confirmedEnglish, fromRegion: input.isRegion)
                }
                try Task.checkCancellation()
                guard trigger.isAtOrigin else { closePanel(); return }
                let duration = 1000 * (ProcessInfo.processInfo.systemUptime - started)
                panel.show(at: anchor, source: source, answer: answer, engine: options.provider, duration: duration)
            } catch {
                if Task.isCancelled { return }
                if error is CancellationError || !trigger.isAtOrigin { closePanel(); return }
                if let fallback = error as? NeedsRegion {
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == fallback.pid else {
                        closePanel()
                        return
                    }
                    if trigger.running && trigger.gesture.allowRegion {
                        panel.show(at: anchor, source: "", answer: nil,
                            error: L("This app didn’t share the selected text. Select an area to translate it.", "应用未提供选中文字，可框选需要翻译的区域。"),
                            engine: options.provider, offerRegion: true)
                        return
                    }
                    panel.show(at: anchor, source: "", answer: nil,
                        error: L("No readable selection. In General, enable Translate Region and \(LanguageUI.screenPermission).", "未能读取选区。请在通用中打开框选翻译并授权「\(LanguageUI.screenPermission)」。"),
                        engine: options.provider)
                    return
                }
                let reason = (error as? Notice)?.message ?? L("Could not translate. Check the connection and your translation settings.", "翻译失败，请检查网络连接和翻译服务设置。")
                panel.show(at: anchor, source: currentSource, answer: nil, error: reason, engine: options.provider)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        closePanel()
        trigger.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }
}
