import AppKit
import SwiftUI

private struct NeedsRegion: Error {
    let pid: pid_t
}

enum TranslationInput {
    case hover(CGPoint, CGRect, Bool, pid_t)
    case selection(CGPoint, pid_t)
    case area(CGRect)
    case manual(String)

    // 不在主线程发 AX 消息或运行 Vision。屏幕仅在用户触发时单次读取。
    func read() async throws -> SourceText {
        switch self {
        case .manual(let text): return SourceText(text)
        case .hover(let point, let bounds, let checked, let origin):
            let front = NSWorkspace.shared.frontmostApplication
            guard front?.processIdentifier == origin else { throw CancellationError() }
            let weChat = front?.bundleIdentifier == WeChatSelection.bundleID
            let mail = front?.bundleIdentifier == "com.apple.mail"
            let copyAllowed = weChat ? await WeChatSelection.enabled : false
            do {
                if let text = try AccessibleText.read(at: point, selectionOnly: copyAllowed, wordOnly: checked, expectedPID: origin) {
                    return SourceText(text)
                }
            } catch is AccessibleText.MissingWebArea {
                // 用户刚过长按门槛就松键时，定时查询可能尚未开始。
                if !checked, let text = try await AccessibleText.selection(at:point,pid:origin) { return SourceText(text) }
                throw NeedsRegion(pid:origin)
            }
            if weChat || mail, let pid = front?.processIdentifier {
                if copyAllowed, let text = await WeChatSelection.copy(from: pid) { return SourceText(text) }
                if copyAllowed, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                   let word = try AccessibleText.read(at:point,wordOnly:true) {return SourceText(word)}
                throw NeedsRegion(pid:pid)
            }
            try Task.checkCancellation()
            // 只有取词失败才需要计算截屏边界，成功时不枚举屏幕。
            let crop = await MainActor.run {
                ScreenSpace.display(at: point).map { bounds.intersection(ScreenSpace.flip($0.frame)) }
            }
            guard let crop, !crop.isEmpty, NSWorkspace.shared.frontmostApplication?.processIdentifier == origin else { throw CancellationError() }
            return try await ScreenText.capture(crop, pointer: point)
        case .selection(let point, let pid):
            // 给网页正文留出提交鼠标抬起后最终选区的时间，避免仍取到拖动中的旧范围。
            let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let web = bundle == "com.apple.mail" || bundle == AccessibleText.codexID
            try await Task.sleep(nanoseconds: web ? 35_000_000 : 6_000_000)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw CancellationError() }
            if let text = try await AccessibleText.selection(at:point,pid:pid) { return SourceText(text) }
            // 消息控件有时在鼠标抬起后才提交选区，失败时只再查一次。
            try await Task.sleep(nanoseconds: 44_000_000)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw CancellationError() }
            if let text = try await AccessibleText.selection(at:point,pid:pid) { return SourceText(text) }
            if let text = await WeChatSelection.copy(from:pid) { return SourceText(text) }
            throw NeedsRegion(pid:pid)
        case .area(let rect):
            // 选框已同步移出窗口栈，取样由事件回调结束后的异步任务提交。
            return try await ScreenText.capture(rect.integral)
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
    private var translator = Translator()
    private var work: Task<Void, Never>?
    private var progress: Task<Void, Error>?
    private var probe: Task<Void, Never>?
    private var releasePoint: CGPoint?
    private var checkedSelection = false
    private var usedSelection = false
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
        trigger.reachedHold = { [weak self] point in self?.probeSelection(at:point) }
        trigger.interruptHold = { [weak self] in self?.stopProbe() }
        trigger.lookup = { [weak self] point in self?.finishPress(at:point) }
        trigger.selected = { [weak self] point in
            guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            self?.run(.selection(point,pid),at:CGRect(origin:point,size:.zero))
        }
        trigger.beginRegion = { OCRService.shared.prime() }
        trigger.promptRegion = { [weak self] point in self?.outline.arm(at: point) }
        // 屏幕休眠或会话切换可能丢失抬键事件，避免解锁后仍留在框选状态。
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(endInteraction), name: name, object: nil)
        }
        trigger.showSelection = { [weak self] rect, bar in
            guard let self else { return }
            self.outline.pointer = self.trigger.dragPoint
            self.outline.show(rect, toolbar: bar)
        }
        trigger.translateRegion = { [weak self] rect in
            // 先让按键事件返回系统。不在事件回调内强制刷新整屏。
            self?.run(.area(rect), at: rect)
        }
        trigger.dismiss = { [weak self] in self?.closePanel() }
        trigger.contains = { [weak self] point in
            guard let panel = self?.cachedPanel else { return false }
            return panel.isVisible && panel.frame.contains(ScreenSpace.flip(point))
        }
        refresh()
        if !state.listening || !UserDefaults.standard.bool(forKey: "welcomed") { openSettings() }
    }

    // 先在原应用中查询已有选区。没有选区时不弹窗，仍可以继续按住触发键拖动。
    private func probeSelection(at point: CGPoint) {
        stopProbe()
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        trigger.resolving = true
        probe = Task { @MainActor in
            defer { if !Task.isCancelled { self.trigger.resolving = false } }
            let text: String?
            do {
                text = try await AccessibleText.selection(at:point,pid:pid)
            } catch {
                guard !Task.isCancelled else { return }
                self.probe = nil
                self.usedSelection = true
                if self.releasePoint != nil { self.stopProbe() }
                return
            }
            guard !Task.isCancelled else { return }
            self.probe = nil
            self.checkedSelection = true
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                self.usedSelection = true
            } else if let text {
                self.usedSelection = true
                self.run(.manual(text), at: CGRect(origin: point, size: .zero))
            }
            if let released = self.releasePoint { self.finishPress(at: released) }
        }
    }

    private func stopProbe() {
        probe?.cancel()
        probe = nil
        trigger.resolving = false
        releasePoint = nil
        checkedSelection = false
        usedSelection = false
    }

    private func finishPress(at point: CGPoint) {
        if probe != nil {
            releasePoint = point
            return
        }
        let handled = usedSelection
        let checked = checkedSelection
        let origin = trigger.originPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        defer { stopProbe() }
        guard !handled, let origin else { return }
        let crop = CGRect(x: point.x - 200, y: point.y - 32, width: 400, height: 64).integral
        run(.hover(point, crop, checked, origin), at: CGRect(origin: point, size: .zero))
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
        pauseItem = menu.addItem(withTitle: L("Pause", "暂停取词"), action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit Light Translate", "退出轻译"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        // 菜单栏应用也需要编辑菜单，密码框和文本输入才支持标准复制粘贴快捷键。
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
        trigger.gesture.allowRegion = state.region && state.screen
        state.listening = !state.paused && state.accessible && trigger.start()
        if state.screen && state.listening && !attemptedPreparation && !UserDefaults.standard.bool(forKey: "preparedOCR18") {
            attemptedPreparation = true
            state.preparingOCR = true
            Task {
                let prepared = await Task.detached(priority: .utility) { ScreenText.prepareRecognition() }.value
                state.preparingOCR = false
                (preferences?.contentView as? SettingsBoard)?.sync()
                if prepared { UserDefaults.standard.set(true, forKey: "preparedOCR18") }
            }
        }
        (preferences?.contentView as? SettingsBoard)?.sync()
        pauseItem.title = state.paused ? L("Resume", "继续取词") : L("Pause", "暂停取词")
        let icon = state.paused ? "pause.circle" : "character.bubble"
        statusItem.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: LanguageUI.name)
        statusItem.button?.toolTip = LanguageUI.name + " · " + state.options.provider.title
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
                var position = anchor
                guard trigger.isAtOrigin else { closePanel(); return }
                if case .hover(_, let crop, _, _) = input, currentSource.isEmpty {
                    position.origin.y = crop.maxY
                }
                panel.show(at: position, source: currentSource, answer: nil, engine: options.provider)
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
                    async let translated = service.translate(source, options: options, confirmedEnglish: inputText.confirmedEnglish)
                    _ = panel
                    answer = try await translated
                } else {
                    answer = try await service.translate(source, options: options, confirmedEnglish: inputText.confirmedEnglish)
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
    }
}
