import AppKit
import ApplicationServices

enum TriggerKey: String, CaseIterable {
    case fn, leftOption, rightOption

    // 对应 HIToolbox 的 kVK_Function、kVK_Option 和 kVK_RightOption。
    var code: Int64 {
        switch self {
        case .fn: return 63
        case .leftOption: return 58
        case .rightOption: return 61
        }
    }
    var flag: CGEventFlags { self == .fn ? .maskSecondaryFn : .maskAlternate }
    var title: String {
        switch self {
        case .fn: return "Fn"
        case .leftOption: return L("Left Option","左 Option")
        case .rightOption: return L("Right Option","右 Option")
        }
    }
    static func current(in defaults: UserDefaults = .standard) -> Self {
        if let raw = defaults.string(forKey:"triggerKey"), let key = Self(rawValue: raw) { return key }
        // 旧版只在用户主动切换时写入此项。未选择过的用户采用新默认值。
        if let right = defaults.object(forKey:"rightOption") as? Bool { return right ? .rightOption : .leftOption }
        return .fn
    }
    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey:"triggerKey")
    }
}

// 用事件时间戳判断长按。单击、组合键和空闲期间均无需定时器。
struct TriggerGesture {
    enum Action: Equatable {
        case pass, swallow, readSelection(CGPoint), startText, plainText, selection(CGPoint)
        case begin, arm(CGPoint), draw(CGRect), edit(CGRect, CGRect), finish(CGRect), cancel
    }
    static let threshold: UInt64 = 200_000_000
    var key: TriggerKey = .fn
    var allowRegion = true
    // 系统已返回图像，松键或进入框选时结束预览。
    var frozenReady = false
    private var pressed: UInt64?
    private var leftStart: CGPoint?
    private var dragButton: CGEventType?
    private var afterUp: Action?
    private(set) var waitingForDrag = false
    private var initialRightPress = false
    private(set) var editor: RegionEditor?
    var waitingForHold: Bool { pressed != nil }
    var tracking: Bool { waitingForDrag || pressed != nil || leftStart != nil || dragButton != nil || editor != nil }
    mutating func reset() {
        frozenReady = false
        pressed = nil
        leftStart = nil
        editor = nil
        dragButton = nil
        afterUp = nil
        waitingForDrag = false
        initialRightPress = false
    }

    mutating func arm() {
        reset()
        waitingForDrag = true
    }

    mutating func handle(_ type: CGEventType, flags: CGEventFlags, code: Int64, point p: CGPoint,
                         time: UInt64, screen: CGRect = .infinite, clicks:Int64 = 1) -> Action {
        let pressedKey = flags.contains(key.flag)
        let modifiers: CGEventFlags = [.maskShift, .maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]
        let combined = !flags.intersection(modifiers.subtracting(key.flag)).isEmpty
        let held = pressed.map { frozenReady || (time >= $0 && time - $0 >= Self.threshold) } ?? false
        let enter = type == .keyDown && (code == 36 || code == 76)
        // 触控板双指点按只发送一次右键按下和抬起。松开触发键后仍可单指拖选。
        if waitingForDrag {
            if enter { return .swallow }
            if type == .keyDown || type == .otherMouseDown {
                reset()
                return .cancel
            }
            if type == .leftMouseDown || type == .rightMouseDown {
                waitingForDrag = false
                editor = RegionEditor(start: p, limits: screen)
                dragButton = type == .leftMouseDown ? .leftMouseUp : .rightMouseUp
                return .begin
            }
            return type == .scrollWheel ? .swallow : .pass
        }
        // 捕获右键开始的拖动，或进入已有选框的调整。松开触发键不会提前截屏。
        if let end = dragButton {
            if type == .keyDown && code == 53 {
                editor = nil
                afterUp = .swallow
                return .cancel
            }
            if type == end {
                dragButton = nil
                let canArm = initialRightPress
                initialRightPress = false
                if let action = afterUp {
                    afterUp = nil
                    editor = nil
                    return action
                }
                editor?.drag(to:p)
                if canArm, let area = editor?.box, area.width < 6, area.height < 6 {
                    arm()
                    return .arm(p)
                }
                guard let crop = editor, crop.box.width >= 6, crop.box.height >= 6 else {
                    editor = nil
                    return .cancel
                }
                return .edit(crop.box,crop.toolbar)
            }
            let moved = end == .rightMouseUp ? CGEventType.rightMouseDragged : .leftMouseDragged
            if type == moved {
                if afterUp != nil { return .swallow }
                editor?.drag(to:p)
                if let crop = editor { return .draw(crop.box) }
                return .swallow
            }
            return .pass
        }
        if let crop = editor {
            if type == .keyDown {
                editor = nil
                if code == 36 || code == 76 { return .finish(crop.box) }
                return .cancel
            }
            if type == .leftMouseDown || type == .rightMouseDown {
                dragButton = type == .leftMouseDown ? .leftMouseUp : .rightMouseUp
                if crop.toolbar.contains(p) {
                    afterUp = p.x < crop.toolbar.minX + 82 ? .cancel : .finish(crop.box)
                } else if clicks >= 2 && crop.box.contains(p) {
                    afterUp = .finish(crop.box)
                } else if crop.limits.contains(p) {
                    editor?.begin(at:p)
                } else {
                    // 已经定格在起始屏幕。越屏点击不能改用另一块屏幕的实时画面。
                    afterUp = .cancel
                }
                return .swallow
            }
            return type == .scrollWheel ? .swallow : .pass
        }
        if let start = leftStart {
            if type == .leftMouseUp {
                leftStart = nil
                if hypot(p.x-start.x,p.y-start.y) >= 3 { return .selection(p) }
                return .plainText
            }
            if type == .leftMouseDragged {return .plainText}
            if type == .keyDown {leftStart = nil}
            return .pass
        }
        if type == .flagsChanged {
            // 方向键等也会带 Fn 标志，只有对应物理键的修饰键事件才可开始计时。
            guard code == key.code, !combined else { pressed = nil; return .pass }
            if pressedKey {
                if pressed == nil { pressed = time }
                return .pass
            }
            pressed = nil
            return held ? .readSelection(p) : .pass
        }
        if held && !combined {
            // 已看到指定触发键的按下且尚未收到松开。部分右键事件不再携带 Fn/Option 标志。
            if type == .rightMouseDown && allowRegion {
                pressed = nil
                editor = RegionEditor(start:p,limits:screen)
                dragButton = .rightMouseUp
                initialRightPress = true
                return .begin
            }
            if frozenReady && type == .keyDown && code == 53 {
                reset()
                return .cancel
            }
            if type == .leftMouseDown && pressedKey {
                pressed = nil
                leftStart = p
                return .startText
            }
        }
        if type != .leftMouseUp && type != .rightMouseUp { pressed = nil }
        return .pass
    }
}

final class GlobalTrigger {
    var reachedHold: (CGPoint) -> Void = { _ in }
    var interruptHold: () -> Void = {}
    private var holdTimer: DispatchWorkItem?
    var readSelection: (CGPoint) -> Void = { _ in }
    var selected: (CGPoint) -> Void = { _ in }
    var beginRegion: (CGPoint) -> Void = { _ in }
    var promptRegion: (CGPoint) -> Void = { _ in }
    private(set) var dragPoint: CGPoint?
    var showSelection: (CGRect?,CGRect?) -> Void = { _,_ in }
    var translateRegion: (CGRect) -> Void = { _ in }
    var dismiss: () -> Void = {}
    var contains: (CGPoint) -> Bool = { _ in false }
    var gesture = TriggerGesture()
    // 同一手势从查询转到显示时，动作监听已在工作，避免反复向系统查询端口。
    var displaying = false {
        didSet { if oldValue != displaying && !gesture.tracking && !resolving { updateTracking() } }
    }
    var resolving = false {
        didSet { if oldValue != resolving && !gesture.tracking && !displaying { updateTracking() } }
    }
    private(set) var originPID: pid_t?
    private var activationObserver: NSObjectProtocol?
    private var needsEvents: Bool { gesture.tracking || displaying || resolving }

    // 手势、异步选区查询和浮窗共用一次前台应用观察。结束后不再接收日常切换事件。
    private func observeOrigin(_ needed: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        if !needed {
            if let activationObserver { center.removeObserver(activationObserver) }
            activationObserver = nil
            originPID = nil
        } else if activationObserver == nil {
            originPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            activationObserver = center.addObserver(forName:NSWorkspace.didActivateApplicationNotification,
                object:nil,queue:.main) { [weak self] note in
                guard let self, let pid = self.originPID,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.processIdentifier != pid else { return }
                // 此通知可能先于 frontmostApplication 的更新，不能再用旧值否决切换。
                self.cancelGesture()
                self.dismiss()
            }
        }
    }

    var isAtOrigin: Bool {
        guard let originPID else { return true }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == originPID
    }
    private var modifierTap: CFMachPort?
    private var actionTap: CFMachPort?
    private var sources: [CFRunLoopSource] = []
    var running: Bool { modifierTap != nil }

    func start() -> Bool {
        if running { return true }
        guard AXIsProcessTrusted() else { return false }
        // 待机时只收修饰键变化。按下指定触发键或浮窗显示期间才需要其他事件。
        modifierTap = makeTap([.flagsChanged])
        actionTap = makeTap([.keyDown, .leftMouseDown, .leftMouseDragged, .leftMouseUp,
                             .rightMouseDown, .rightMouseDragged, .rightMouseUp, .otherMouseDown, .scrollWheel])
        guard modifierTap != nil, actionTap != nil else {
            stop()
            return false
        }
        updateTracking()
        return true
    }

    func arm(at point: CGPoint) {
        guard running, gesture.allowRegion else { return }
        // 先进入等待状态，关闭提示窗时保持动作监听连续，避免一关一开。
        cancelHold()
        gesture.arm()
        updateTracking()
        dismiss()
        promptRegion(point)
    }

    private func cancelHold() {
        holdTimer?.cancel()
        holdTimer = nil
        interruptHold()
    }

    // 一次按下只安排一次检查。松键、开始拖动或组合键都会撤销。
    private func scheduleHold() {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.gesture.waitingForHold else { return }
            self.holdTimer = nil
            guard self.isAtOrigin else { self.cancelGesture(); self.dismiss(); return }
            if let point = CGEvent(source: nil)?.location { self.reachedHold(point) }
        }
        holdTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .nanoseconds(Int(TriggerGesture.threshold)), execute: item)
    }

    func cancelGesture() {
        cancelHold()
        gesture.reset()
        dragPoint = nil
        showSelection(nil,nil)
        updateTracking()
    }

    func stop() {
        cancelHold()
        for source in sources { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        for tap in [modifierTap, actionTap].compactMap({ $0 }) { CFMachPortInvalidate(tap) }
        sources.removeAll()
        modifierTap = nil
        actionTap = nil
        observeOrigin(false)
        gesture.reset()
        showSelection(nil,nil)
    }

    private func makeTap(_ types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
                let listener = Unmanaged<GlobalTrigger>.fromOpaque(info!).takeUnretainedValue()
                if listener.consume(type, event) { return nil }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        sources.append(source)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return tap
    }

    private func updateTracking() {
        guard let tap = actionTap else { return }
        let needed = needsEvents
        observeOrigin(needed)
        if CGEvent.tapIsEnabled(tap: tap) != needed { CGEvent.tapEnable(tap: tap, enable: needed) }
    }

    // 事件回调不做跨进程读取文字、截图或网络请求，也不解析输入的字符。
    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS 也会异步报告本程序主动停用的端口。两端状态仍符合当前手势时，
            // 旧通知不应清除用户刚刚开始的框选。真正的超时或端口失效仍执行复位。
            if type == .tapDisabledByUserInput,
               let modifierTap, CGEvent.tapIsEnabled(tap: modifierTap),
               let actionTap, CGEvent.tapIsEnabled(tap: actionTap) == needsEvents {
                return false
            }
            if let tap = modifierTap { CGEvent.tapEnable(tap: tap, enable: true) }
            cancelHold()
            gesture.reset()
            showSelection(nil,nil)
            updateTracking()
            return false
        }
        let code = (type == .flagsChanged || type == .keyDown) ? event.getIntegerValueField(.keyboardEventKeycode) : 0
        let point = event.location
        let wasWaiting = gesture.waitingForHold
        let pendingHold = holdTimer != nil
        let tracking = gesture.tracking
        defer { if tracking != gesture.tracking { updateTracking() } }
        let down = type == .leftMouseDown || type == .rightMouseDown
        let needsScreen = down && (gesture.waitingForDrag || gesture.editor != nil || (wasWaiting && type == .rightMouseDown))
        let screen = needsScreen ? ScreenSpace.display(at:point).map { ScreenSpace.flip($0.frame) } ?? .infinite : .infinite
        let action = gesture.handle(type, flags:event.flags, code:code, point:point, time:event.timestamp,
                                    screen:screen, clicks:down ? event.getIntegerValueField(.mouseEventClickState) : 1)
        if !wasWaiting && gesture.waitingForHold {
            interruptHold()
            scheduleHold()
        }
        if wasWaiting && !gesture.waitingForHold {
            holdTimer?.cancel()
            holdTimer = nil
            // 直接松键保留已发出的选区查询。开始拖动或取消后，迟到的查询不能覆盖框选。
            switch action {
            case .readSelection: break
            default: interruptHold()
            }
            // 拖动和触控板框选都要接手原帧。切勿在原应用的弹窗消失后重截。
            gesture.frozenReady = false
            switch action {
            case .begin, .arm: break
            default: showSelection(nil,nil)
            }
        }
        switch action {
        case .readSelection, .selection, .finish:
            guard isAtOrigin else { cancelGesture(); dismiss(); return false }
        default: break
        }
        switch action {
        case .readSelection(let point):
            // 恰好达到门槛就松开时，定时器可能尚未执行。只补这一次选区查询。
            if pendingHold { readSelection(point) }
        case .startText, .plainText, .selection:
            // 只从选字鼠标事件去掉当前触发键，保留其余修饰键和普通快捷键。
            if action == .startText { dismiss() }
            event.flags.remove(gesture.key.flag)
            if case .selection(let point) = action { selected(point) }
        case .begin:
            dragPoint = nil
            dismiss()
            beginRegion(point)
            return true
        case .arm(let point):
            dragPoint = nil
            promptRegion(point)
            return true
        case .draw(let rect):
            dragPoint = point
            showSelection(rect,nil)
            return true
        case .edit(let rect,let bar):
            dragPoint = nil
            showSelection(rect,bar)
            return true
        case .finish(let rect):
            // 把定格帧移交识别后再清空选框。此处不能先走取消路径。
            translateRegion(rect)
            return true
        case .cancel:
            showSelection(nil,nil)
            return true
        case .swallow: return true
        case .pass:
            if (displaying || resolving) && type == .keyDown && code == 53 {
                cancelHold()
                dismiss()
                return true
            }
            if (displaying || resolving) && (down || type == .otherMouseDown) && !contains(point) {
                cancelHold()
                dismiss()
            }
        }
        return false
    }
}
