import AppKit
import ApplicationServices
import ScreenCaptureKit

struct Notice: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum AccessibleText {
    private static func value(_ element: AXUIElement, _ name: String, _ param: CFTypeRef? = nil) -> CFTypeRef? {
        var result: CFTypeRef?
        if let param {
            AXUIElementCopyParameterizedAttributeValue(element, name as CFString, param, &result)
        } else {
            AXUIElementCopyAttributeValue(element, name as CFString, &result)
        }
        return result
    }

    private static func element(_ item: CFTypeRef?) -> AXUIElement? {
        guard let item, CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        return (item as! AXUIElement)
    }

    // 邮件正文、网页中的选区可能横跨多个静态文本节点，只有上层文档知道完整范围。
    private static func documentSelection(_ view: AXUIElement) -> String? {
        guard let markers = value(view, "AXSelectedTextMarkerRange") else { return nil }
        return value(view, "AXStringForTextMarkerRange", markers) as? String
    }

    // 一次取得同一控件的选区属性，避免为每个空属性与前台应用往返。
    private static let selectionFields = [
        kAXRoleAttribute, kAXSelectedTextAttribute, kAXSelectedTextRangeAttribute,
        kAXSelectedTextRangesAttribute, kAXParentAttribute
    ]

    private static func selectionValues(_ view: AXUIElement) -> (role: String?, text: String?, parent: AXUIElement?) {
        var values: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(view, selectionFields as CFArray, [], &values)
        let fields = values as? [AnyObject]
        // 个别应用仅实现逐个属性的查询。保留原查询方式，密码框检查仍在取选区之前。
        let batch = status == .success && fields?.count == selectionFields.count ? fields : nil
        func field(_ index: Int) -> CFTypeRef? {
            if let batch { return batch[index] }
            return value(view, selectionFields[index])
        }
        let role = field(0) as? String
        if role == kAXWindowRole || role == kAXApplicationRole { return (role, nil, nil) }
        let parent = element(field(4))
        if let text = field(1) as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (role, text, parent)
        }
        if let token = field(2), let text = textInRange(token, on: view) { return (role, text, parent) }
        if let ranges = field(3) as? [AXValue], !ranges.isEmpty {
            let parts = ranges.compactMap { textInRange($0, on: view) }
            if !parts.isEmpty { return (role, parts.joined(separator: "\n"), parent) }
        }
        return (role, nil, parent)
    }

    private static func textInRange(_ token: CFTypeRef, on view: AXUIElement) -> String? {
        guard CFGetTypeID(token) == AXValueGetTypeID() else { return nil }
        let reference = token as! AXValue
        var range = CFRange()
        guard AXValueGetValue(reference, .cfRange, &range), range.location >= 0, range.length > 0 else { return nil }
        if let text = value(view, kAXStringForRangeParameterizedAttribute, reference) as? String, !text.isEmpty {
            return text
        }
        if let text = value(view, kAXAttributedStringForRangeParameterizedAttribute, reference) as? NSAttributedString,
           !text.string.isEmpty { return text.string }
        if let text = value(view, kAXValueAttribute) as? String,
           let slice = Range(NSRange(location:range.location,length:range.length), in:text) {
            return String(text[slice])
        }
        return nil
    }

    static let edgeID = "com.microsoft.edgemac"
    static let codexID = "com.openai.codex"
    struct MissingWebArea: Error {}

    struct SelectionInfo {
        var text: String?
        var overControl = false

        // 复用命中位置已有的角色，只看指针所在的父链。焦点可能仍在另一个控件上。
        mutating func note(_ role: String?, atPointer: Bool) {
            guard atPointer, !overControl else { return }
            switch role {
            case kAXButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXMenuItemRole, kAXMenuBarItemRole:
                overControl = true
            default: break
            }
        }
    }

    static func selection(at point: CGPoint, pid: pid_t) async throws -> String? {
        try await selectionInfo(at:point,pid:pid).text
    }

    // Edge 第一次提供网页辅助信息及鼠标抬起后的选区提交都可能晚于触发事件。
    // 限制重试次数和继续发起请求的时间，已有结果或用户转去拖框时立即停止。
    static func edgeSelection(_ read: () throws -> SelectionInfo) async throws -> SelectionInfo {
        let end = ContinuousClock.now + .milliseconds(260)
        try Task.checkCancellation()
        var info = try read()
        for ms in [24, 52, 96] {
            guard info.text == nil, !info.overControl,
                  ContinuousClock.now + .milliseconds(ms) < end else { break }
            try await Task.sleep(for: .milliseconds(ms))
            try Task.checkCancellation()
            guard ContinuousClock.now < end else { break }
            info = try read()
        }
        try Task.checkCancellation()
        return info
    }

    // 只在用户主动取选区、Codex 仍只提供空滚动区时请求一次正文信息。
    // 请求只作用于当前进程。这里不更改系统权限，也不打开临时复制。
    static func selectionInfo(at point: CGPoint, pid: pid_t) async throws -> SelectionInfo {
        func read() throws -> SelectionInfo {
            var info = SelectionInfo()
            let text = try readSelection(at:point, expectedPID:pid, info:&info)
            info.text = text
            return info
        }
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == edgeID {
            return try await edgeSelection(read)
        }
        do {
            return try read()
        } catch is MissingWebArea {
            try Task.checkCancellation()
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw CancellationError() }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.16)
            let key = "AXEnhancedUserInterface"
            let request = (value(app,key) as? Bool) == false
            if request {
                // 部分版本实际已切换却返回 notImplemented，必须按原状态收尾。
                _ = AXUIElementSetAttributeValue(app,key as CFString,kCFBooleanTrue)
            }
            defer {
                if request { _ = AXUIElementSetAttributeValue(app,key as CFString,kCFBooleanFalse) }
            }
            for ms in [16,36,80,120] {
                try await Task.sleep(nanoseconds:UInt64(ms) * 1_000_000)
                do { return try read() }
                catch is MissingWebArea { continue }
            }
            return SelectionInfo()
        }
    }

    private static func readSelection(at point: CGPoint, expectedPID: pid_t, info: inout SelectionInfo) throws -> String? {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = front.processIdentifier
        if expectedPID != pid { throw CancellationError() }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.16)
        let edge = front.bundleIdentifier == edgeID
        // Chromium 会按需提供辅助信息。先查询应用角色，不切换浏览器设置或读写剪贴板。
        if edge { _ = value(app, kAXRoleAttribute) }
        var target: AXUIElement?
        // 透明置顶窗口可能截获系统级坐标查询。选区以触发时的前台应用为准。
        AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &target)
        let focus = element(value(app, kAXFocusedUIElementAttribute))
        var roots = [AXUIElement]()
        if let target { roots.append(target) }
        if let focus, !roots.contains(focus) { roots.append(focus) }
        for view in roots {
            if (value(view, kAXSubroleAttribute) as? String) == kAXSecureTextFieldSubrole {
                throw Notice(L("Text in a password field is protected.", "密码输入框不支持读取选区。"))
            }
        }
        if front.bundleIdentifier == codexID && focus == nil {
            if target == nil { throw MissingWebArea() }
            if let target, value(target,kAXRoleAttribute) as? String == kAXScrollAreaRole,
               (value(target,kAXChildrenAttribute) as? [AXUIElement])?.isEmpty != false {
                throw MissingWebArea()
            }
        }
        if edge || front.bundleIdentifier == codexID {
            // 跨节点选区可能只在命中点或焦点提供整段文本标记。
            var exposed = false
            for view in roots {
                try Task.checkCancellation()
                if let text = documentSelection(view) {
                    exposed = true
                    if !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return text }
                }
            }
            // Edge 的空标记不代表父文档为空，继续查询普通选区及文档。
            if exposed && !edge {
                for view in roots {
                    if let text = value(view,kAXSelectedTextAttribute) as? String,
                       !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return text }
                }
                return nil
            }
        }
        var visited = Set<AXUIElement>()
        var selection: String?
        for root in roots {
            let atPointer = root == target
            var node: AXUIElement? = root
            // 只沿命中点与焦点的父链查找，不扫描整棵树或读取整封邮件。
            for _ in 0..<(edge ? 28 : 14) {
                try Task.checkCancellation()
                guard let view = node, visited.insert(view).inserted else { break }
                let (role, selected, parent) = selectionValues(view)
                info.note(role, atPointer:atPointer)
                if role == kAXWindowRole || role == kAXApplicationRole { break }
                if role == "AXWebArea" || role == "AXDocument" {
                    if let text = documentSelection(view),
                       !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return text }
                }
                if let text = selected, !text.isEmpty {
                    if let previous = selection {
                        if text.contains(previous) { selection = text }
                    } else { selection = text }
                }
                if role == kAXTextAreaRole || role == kAXTextFieldRole {
                    if let selection { return selection }
                    break
                }
                if role == "AXWebArea" { break }
                node = parent
            }
            if let selection { return selection }
        }
        return nil
    }
}

enum ScreenText {
    static func prepareRecognition() -> Bool {
        OCRService.prepareRecognition()
    }

    static func snapshot(_ rect: CGRect) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else {
            throw Notice(L("In General, allow \(LanguageUI.screenPermission) to recognize text.", "请在「轻译设置 → 通用」中开启「\(LanguageUI.screenPermission)」以识别文字。"))
        }
        try Task.checkCancellation()
        let image: CGImage
        do {
            // 定格框选限定在单屏。只取显示器描述，按当前布局定位，避免矩形快捷接口残留图像。
            let content = try await SCShareableContent.currentProcess
            guard let display = content.displays.first(where: { CGDisplayBounds($0.displayID).contains(rect) }) else {
                throw Notice(L("Select an area on one display.", "请在同一显示器内重新框选。"))
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = try captureConfiguration(rect, displayBounds: CGDisplayBounds(display.displayID),
                                                  scale: CGFloat(filter.pointPixelScale))
            try Task.checkCancellation()
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch let error as Notice {
            throw error
        } catch {
            try Task.checkCancellation()
            throw Notice(L("Could not capture this area. Check \(LanguageUI.screenPermission) or try unprotected content.", "无法截取该区域。请检查「\(LanguageUI.screenPermission)」权限，或换一处未受保护的内容。"))
        }
        try Task.checkCancellation()
        return image
    }

    // sourceRect 用屏幕内的逻辑点，输出尺寸用物理像素。空矩形会让系统取整屏，不能提交。
    static func captureConfiguration(_ rect: CGRect, displayBounds: CGRect, scale: CGFloat) throws -> SCStreamConfiguration {
        guard !rect.isEmpty, displayBounds.contains(rect) else {
            throw Notice(L("Select an area on one display.", "请在同一显示器内重新框选。"))
        }
        let config = SCStreamConfiguration()
        config.sourceRect = rect.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
        config.width = Int((rect.width * scale).rounded())
        config.height = Int((rect.height * scale).rounded())
        config.showsCursor = false
        return config
    }

    static func recognizeLive(_ image: CGImage, bounds: CGRect, pointer: CGPoint? = nil) async throws -> SourceText {
        try await OCRService.shared.recognize(image, bounds: bounds, pointer: pointer)
    }
}

// 仅在微信兼容选项开启且 AX 无选区时请求复制。正常使用不读取剪贴板，也不订阅剪贴板变化。
@MainActor enum WeChatSelection {
    nonisolated static let bundleID = "com.tencent.xinWeChat"
    // 不沿用旧版授权，只有本次运行中本人明确打开后才会尝试。
    static var enabled = false
    private static var copying = false

    static func copy(from pid: pid_t) async -> String? {
        guard enabled, !Task.isCancelled, !copying,
              let app=NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == pid, app.bundleIdentifier == bundleID else { return nil }
        copying = true
        defer { copying = false }
        return await withTemporaryCopy(on: .general, stillActive: {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }) {
            // 只发给触发时的微信进程，不向整个桌面注入快捷键。
            for down in [true,false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: down)
                event?.flags = .maskCommand
                event?.postToPid(pid)
            }
        }
    }

    static func withTemporaryCopy(on board: NSPasteboard, stillActive: () -> Bool, send: () -> Void) async -> String? {
        let before = board.changeCount
        guard let items = board.pasteboardItems else { return nil }
        var saved: [NSPasteboardItem] = []
        // 只暂存普通文字的全部格式。文件、图片、保密内容以及无法还原的项目保持原状。
        for original in items {
            guard original.types.contains(.string), !original.types.contains(.fileURL),
                  !original.types.contains(.png), !original.types.contains(.tiff),
                  !original.types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            else { return nil }
            let clone = NSPasteboardItem()
            for type in original.types {
                guard let data = original.data(forType:type), clone.setData(data, forType:type) else { return nil }
            }
            saved.append(clone)
        }
        guard before == board.changeCount, stillActive(), !Task.isCancelled else { return nil }
        send()
        // 只等待本次复制。未变化时绝不把上一次的剪贴板文字当成选区。
        for delay in [20,35,60,110] {
            try? await Task.sleep(nanoseconds:UInt64(delay)*1_000_000)
            let current = board.changeCount
            guard stillActive() else { return nil }
            if current == before { continue }
            guard let text = board.string(forType:.string), board.changeCount == current else { return nil }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
            return text.isEmpty || Task.isCancelled ? nil : text
        }
        return nil
    }
}
