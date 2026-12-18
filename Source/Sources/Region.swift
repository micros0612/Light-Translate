import AppKit
import QuartzCore

// 统一在 Quartz 全局坐标中计算，拖动任意一边时，对边保持不动。
struct RegionEditor {
    enum Handle: Int, CaseIterable {
        case nw, n, ne, e, se, s, sw, w, move, draw
        var left: Bool { self == .nw || self == .w || self == .sw }
        var right: Bool { self == .ne || self == .e || self == .se }
        var top: Bool { self == .nw || self == .n || self == .ne }
        var bottom: Bool { self == .sw || self == .s || self == .se }
    }

    var box: CGRect
    let limits: CGRect
    private var initial: CGRect
    private var start: CGPoint
    private var handle: Handle = .draw
    var toolbar: CGRect {
        let width: CGFloat = 206
        let height: CGFloat = 42
        let x = max(limits.minX + 8, min(box.midX - width / 2, limits.maxX - width - 8))
        var y = box.maxY + 14
        if y + height + 8 > limits.maxY {
            y = box.minY - height - 14
            if y < limits.minY + 26 { y = limits.maxY - height - 14 }
        }
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }
    init(start: CGPoint, limits: CGRect) {
        self.start = start
        self.limits = limits
        box = CGRect(origin:start, size:.zero)
        initial = box
    }

    func hit(_ p: CGPoint) -> Handle {
        guard box.insetBy(dx:-9,dy:-9).contains(p) else {return .draw}
        let x = min(9,box.width/3), y = min(9,box.height/3)
        let left = p.x <= box.minX + x, right = p.x >= box.maxX - x
        if p.y <= box.minY + y { return left ? .nw : (right ? .ne : .n) }
        if p.y >= box.maxY - y { return left ? .sw : (right ? .se : .s) }
        return left ? .w : (right ? .e : .move)
    }
    mutating func begin(at p:CGPoint) {
        start = p
        initial = box
        handle = hit(p)
    }
    mutating func drag(to p:CGPoint) {
        let x = min(max(limits.minX,p.x), limits.maxX)
        let y = min(max(limits.minY,p.y), limits.maxY)
        if handle == .draw {
            box = CGRect(x:start.x,y:start.y,width:x-start.x,height:y-start.y).standardized
            return
        }
        let dx = x-start.x, dy = y-start.y
        if handle == .move {
            box.origin.x = max(limits.minX, min(initial.minX+dx,limits.maxX-initial.width))
            box.origin.y = max(limits.minY, min(initial.minY+dy,limits.maxY-initial.height))
            return
        }
        let l = handle.left ? max(limits.minX,min(initial.maxX-6,initial.minX+dx)) : initial.minX
        let r = handle.right ? min(limits.maxX,max(initial.minX+6,initial.maxX+dx)) : initial.maxX
        let t = handle.top ? max(limits.minY,min(initial.maxY-6,initial.minY+dy)) : initial.minY
        let b = handle.bottom ? min(limits.maxY,max(initial.minY+6,initial.maxY+dy)) : initial.maxY
        box = CGRect(x:l,y:t,width:r-l,height:b-t)
    }
}

// 操作条和暗色遮罩共用一个窗口，避免调整时反复创建和合成第二个面板。
private final class CaptureBar: NSView {
    init(size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.cornerRadius = size.height / 2
        layer?.backgroundColor = NSColor(white: 0.16, alpha: 0.97).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 21, cornerHeight: 21, transform: nil)
        layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 4
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        let button = NSView(frame: CGRect(x: 82, y: 5, width: 119, height: 32))
        button.wantsLayer = true
        button.layer?.cornerRadius = 16
        button.layer?.backgroundColor = NSColor(white: 0.985, alpha: 1).cgColor
        addSubview(button)
        let cancel = NSTextField(labelWithString: L("Cancel", "取消"))
        cancel.textColor = .white
        cancel.font = .systemFont(ofSize: 13, weight: .medium)
        cancel.alignment = .center
        cancel.frame = CGRect(x: 4, y: 12, width: 78, height: 18)
        addSubview(cancel)
        let caption = NSTextField(labelWithString: L("Translate", "翻译"))
        caption.textColor = NSColor(white: 0.10, alpha: 1)
        caption.font = .systemFont(ofSize: 13, weight: .semibold)
        caption.sizeToFit()
        let labelX = ((119 - caption.frame.width - 22) / 2).rounded()
        caption.setFrameOrigin(NSPoint(x: labelX, y: ((32 - caption.frame.height) / 2).rounded()))
        button.addSubview(caption)
        let icon = NSImageView(frame: NSRect(x: caption.frame.maxX + 5, y: 9, width: 15, height: 14))
        icon.image = NSImage(systemSymbolName: "return", accessibilityDescription: nil)
        icon.contentTintColor = .darkGray
        button.addSubview(icon)
    }
    required init?(coder: NSCoder) { nil }
}

// 提示条只在首次展示及切换手势或语言时绘制，不增加窗口或鼠标监听。
private enum RegionPrompt {
    static func make(ready: Bool, scale: CGFloat, available: CGFloat) -> CALayer {
        let height: CGFloat = 44
        let card = CALayer()
        card.contentsScale = scale
        card.backgroundColor = NSColor(srgbRed:0.105, green:0.12, blue:0.145, alpha:0.95).cgColor
        card.cornerRadius = 15
        card.cornerCurve = .continuous
        card.borderWidth = 1 / scale
        card.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        card.shadowOpacity = 0.22
        card.shadowRadius = 8
        card.shadowOffset = CGSize(width:0, height:-3)

        let ink = NSColor(white:0.92,alpha:1)
        let accent = NSColor(srgbRed:0.68, green:0.86, blue:1, alpha:1)
        var x: CGFloat = 16
        func label(_ text: String, strong: Bool = false) {
            let font = NSFont.systemFont(ofSize:13, weight:strong ? .semibold : .medium)
            let width = ceil((text as NSString).size(withAttributes:[.font:font]).width) + 1
            let line = CATextLayer()
            line.contentsScale = scale
            line.string = text
            line.font = font
            line.fontSize = font.pointSize
            line.foregroundColor = (strong ? NSColor.white : ink).cgColor
            line.frame = CGRect(x:x,y:12,width:width,height:19)
            card.addSublayer(line)
            x += width
        }
        func divider() {
            x += 14
            let rule = CALayer()
            rule.backgroundColor = NSColor.white.withAlphaComponent(0.24).cgColor
            rule.frame = CGRect(x:x, y:13, width:1/scale, height:18)
            card.addSublayer(rule)
            x += 15
        }
        // 高亮实际按键，保留文字指示，避免只靠颜色辨认。
        func mouse(left: Bool) {
            let body = CAShapeLayer()
            body.contentsScale = scale
            let outline = CGRect(x:x,y:13,width:13,height:18)
            body.path = CGPath(roundedRect:outline,cornerWidth:6.5,cornerHeight:6.5,transform:nil)
            body.fillColor = nil
            body.strokeColor = accent.cgColor
            body.lineWidth = 1.2
            card.addSublayer(body)
            let key = CAShapeLayer()
            key.contentsScale = scale
            let path = CGMutablePath()
            let mid = x + 6.5
            let side: CGFloat = left ? -1 : 1
            path.move(to:CGPoint(x:mid + side*0.6,y:23))
            path.addLine(to:CGPoint(x:mid + side*6.5,y:23))
            path.addLine(to:CGPoint(x:mid + side*6.5,y:24.5))
            path.addQuadCurve(to:CGPoint(x:mid + side*0.6,y:31),
                              control:CGPoint(x:mid + side*6.5,y:30.5))
            path.closeSubpath()
            key.path = path
            key.fillColor = accent.cgColor
            card.addSublayer(key)
            x += 21
        }
        if ready {
            if available >= (LanguageUI.chinese ? 300 : 480) {
                label(L("Screen frozen","画面已定格"),strong:true)
                divider()
            }
            mouse(left:true)
            label(L("Left-drag for text","左拖选字"))
            x += 18
            mouse(left:false)
            label(L("Right-drag to capture","右拖截图"))
        } else {
            label(L("Drag to select an area","拖动框选区域"),strong:true)
            divider()
            let cap = CALayer()
            cap.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor
            cap.cornerRadius = 4
            cap.borderWidth = 1/scale
            cap.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
            cap.frame = CGRect(x:x,y:13,width:30,height:18)
            let esc = CATextLayer()
            esc.contentsScale = scale
            esc.font = NSFont.systemFont(ofSize:11,weight:.medium)
            esc.fontSize = 11
            esc.string = "esc"
            esc.alignmentMode = .center
            esc.foregroundColor = NSColor.white.cgColor
            esc.frame = CGRect(x:0,y:1,width:30,height:15)
            cap.addSublayer(esc)
            card.addSublayer(cap)
            x += 37
            label(L("Cancel","取消"))
        }
        let width = ceil((x + 16) / 2) * 2
        card.bounds = CGRect(x:0,y:0,width:width,height:height)
        card.shadowPath = CGPath(roundedRect:card.bounds,cornerWidth:15,cornerHeight:15,transform:nil)
        return card
    }
}

final class RegionView: NSView {
    private let backdrop = CALayer()
    private let shade = (0..<4).map { _ in CALayer() }
    private let stroke = CALayer()
    private let handles = (0..<8).map { _ in CALayer() }
    private let tagLayer = CALayer()
    private let sizeText = CATextLayer()
    private var bar: CaptureBar?
    private var prompt: CALayer?
    private var promptReady = false
    private var promptChinese = false
    private var editing = false
    private var cursorArea: RegionEditor?
    private var highlighted: Int?
    private var lastCursor: NSCursor?
    private var lastHandle: RegionEditor.Handle?
    private var resizeCursors: [RegionEditor.Handle:NSCursor] = [:]
    private var lastSize = CGSize.zero
    private var lastCanvas = CGSize.zero
    private var nextLabel = 0.0
    private var monitor: NSTrackingArea?
    private let scale: CGFloat

    init(frame: CGRect, scale: CGFloat) {
        self.scale = scale
        super.init(frame: frame)
        wantsLayer = true
        backdrop.contentsGravity = .resize
        layer?.addSublayer(backdrop)
        for tile in shade {
            tile.backgroundColor = NSColor(white: 0, alpha: 0.25).cgColor
            layer?.addSublayer(tile)
        }
        stroke.borderColor = NSColor.white.cgColor
        stroke.borderWidth = 1
        layer?.addSublayer(stroke)
        for (i, dot) in handles.enumerated() {
            dot.isHidden = true
            dot.backgroundColor = NSColor.white.cgColor
            let size: CGSize
            if i < 4 { size = CGSize(width: 8, height: 8) }
            else if i == 4 || i == 6 { size = CGSize(width: 18, height: 4) }
            else { size = CGSize(width: 4, height: 18) }
            dot.bounds = CGRect(origin: .zero, size: size)
            dot.cornerRadius = i < 4 ? 2.75 : 2
            dot.cornerCurve = .continuous
            dot.borderWidth = 0.5
            dot.borderColor = NSColor(white: 0, alpha: 0.2).cgColor
            dot.shadowColor = NSColor.black.cgColor
            dot.shadowOffset = CGSize(width: 0, height: -0.5)
            dot.shadowRadius = 1.5
            dot.shadowOpacity = 0.4
            dot.shadowPath = CGPath(roundedRect: dot.bounds, cornerWidth: dot.cornerRadius, cornerHeight: dot.cornerRadius, transform: nil)
            layer?.addSublayer(dot)
        }
        tagLayer.backgroundColor = NSColor(white: 0.09, alpha: 0.88).cgColor
        tagLayer.cornerRadius = 7
        sizeText.contentsScale = scale
        sizeText.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        sizeText.fontSize = 11
        sizeText.alignmentMode = .center
        sizeText.foregroundColor = NSColor.white.cgColor
        sizeText.frame = CGRect(x: 0, y: 3, width: 88, height: 15)
        tagLayer.addSublayer(sizeText)
        layer?.addSublayer(tagLayer)
    }
    required init?(coder: NSCoder) { nil }

    // 仅在已框选、等待调整时接收此窗口的移动事件，退出后立即撤销。
    private func tracking(_ enabled: Bool) {
        guard editing != enabled else { return }
        editing = enabled
        if !enabled {
            if let highlighted { handles[highlighted].backgroundColor = NSColor.white.cgColor }
            highlighted = nil
            window?.invalidateCursorRects(for:self)
        }
        if let monitor { removeTrackingArea(monitor); self.monitor = nil }
        if enabled {
            let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .inVisibleRect, .cursorUpdate],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            monitor = area
        } else {
            for h in handles { h.isHidden = true }
            lastCursor = nil
            lastHandle = nil
        }
    }
    // 交给 AppKit 注册具体方向的光标矩形，避免系统在 mouseMoved 之后又恢复箭头。
    override func resetCursorRects() {
        guard editing, cursorArea != nil else { return }
        let b = stroke.frame.insetBy(dx:1,dy:1)
        // 局部坐标的第一行在底部。直接登记八个方向，避免逐个查询显示器并做坐标往返。
        let edges: [RegionEditor.Handle] = [.sw,.s,.se, .w,.move,.e, .nw,.n,.ne]
        let w = min(9, b.width / 3)
        let h = min(9, b.height / 3)
        addCursorRect(b.insetBy(dx:w,dy:h), cursor:.openHand)
        let xs = [b.minX - w, b.minX + w, b.maxX - w, b.maxX + w]
        let ys = [b.minY - h, b.minY + h, b.maxY - h, b.maxY + h]
        for row in 0..<3 {
            for col in 0..<3 where row != 1 || col != 1 {
                let r = CGRect(x: xs[col], y: ys[row], width: xs[col+1]-xs[col], height: ys[row+1]-ys[row])
                addCursorRect(r, cursor: cursor(for:edges[row * 3 + col]))
            }
        }
        if let bar { addCursorRect(bar.frame, cursor:.pointingHand) }
    }

    private func cursor(for handle: RegionEditor.Handle) -> NSCursor {
        if let cached = resizeCursors[handle] { return cached }
        let cursor = makeCursor(for:handle)
        resizeCursors[handle] = cursor
        return cursor
    }

    private func makeCursor(for handle: RegionEditor.Handle) -> NSCursor {
        switch handle {
        case .draw: return .crosshair
        case .move: return .openHand
        case .n: return .frameResize(position: .top, directions: .all)
        case .s: return .frameResize(position: .bottom, directions: .all)
        case .w: return .frameResize(position: .left, directions: .all)
        case .e: return .frameResize(position: .right, directions: .all)
        case .nw: return .frameResize(position: .topLeft, directions: .all)
        case .ne: return .frameResize(position: .topRight, directions: .all)
        case .sw: return .frameResize(position: .bottomLeft, directions: .all)
        case .se: return .frameResize(position: .bottomRight, directions: .all)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        lastCursor = nil
        mouseMoved(with: event)
    }
    override func mouseMoved(with event: NSEvent) {
        guard let editor = cursorArea else { return }
        let local = event.locationInWindow
        updatePointer(at: CGPoint(x: editor.limits.minX + local.x, y: editor.limits.maxY - local.y))
    }
    func updatePointer(at p: CGPoint) {
        guard let editor = cursorArea, editing else { return }
        let handle = editor.hit(p)
        // 同一热区内移动不重新向 AppKit 请求缩放指针。系统重置时仍由 cursorUpdate 恢复。
        let onBar = editor.toolbar.contains(p)
        if handle == lastHandle, let lastCursor, onBar == (lastCursor === NSCursor.pointingHand) { return }
        lastHandle = handle
        let shape = onBar ? NSCursor.pointingHand : cursor(for:handle)
        if lastCursor !== shape || NSCursor.current !== shape {
            shape.set()
            lastCursor = shape
        }
        let index = [RegionEditor.Handle.nw,.ne,.se,.sw,.n,.e,.s,.w].firstIndex(of:handle)
        if highlighted != index {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let old = highlighted { handles[old].backgroundColor = NSColor.white.cgColor }
            if let index { handles[index].backgroundColor = NSColor.controlAccentColor.cgColor }
            highlighted = index
            CATransaction.commit()
        }
    }

    func freeze(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        backdrop.contents = image
        stroke.isHidden = true
        tagLayer.isHidden = true
        for tile in shade { tile.frame = .zero }
        lastCanvas = .zero
        CATransaction.commit()
    }

    func hideHint() { prompt?.isHidden = true }

    func showPrompt(ready: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tracking(false)
        bar?.isHidden = true
        stroke.isHidden = true
        tagLayer.isHidden = true
        lastCanvas = .zero
        shade[0].frame = ready ? .zero : bounds
        for tile in shade.dropFirst() { tile.frame = .zero }
        if prompt == nil || promptReady != ready || promptChinese != LanguageUI.chinese {
            prompt?.removeFromSuperlayer()
            promptReady = ready
            promptChinese = LanguageUI.chinese
            prompt = RegionPrompt.make(ready:ready,scale:scale,available:bounds.width-16)
            if let prompt { layer?.addSublayer(prompt) }
        }
        if let prompt {
            let fit = min(1, max(0,bounds.width-16) / prompt.bounds.width)
            prompt.setAffineTransform(CGAffineTransform(scaleX:fit,y:fit))
            prompt.position = CGPoint(x:bounds.midX.rounded(), y:ready ? 60 : bounds.maxY-80)
            prompt.isHidden = false
        }
        CATransaction.commit()
    }

    func suspend() {
        // 窗口可以短暂复用，但撤下时就清空图层，不能把整屏留到四秒后。
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.contents = nil
        CATransaction.commit()
        tracking(false)
        cursorArea = nil
        bar?.isHidden = true
        prompt?.isHidden = true
    }

    func display(box b: CGRect, pointer: CGPoint, editor: RegionEditor?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if stroke.isHidden {
            prompt?.isHidden = true
            stroke.isHidden = false
            tagLayer.isHidden = false
        }
        // 固定的一边无需随其他边反复提交给合成器。松手仍立即应用最终位置。
        let canvas = bounds.size
        let old = stroke.frame.insetBy(dx: 1, dy: 1)
        if old != b || lastCanvas != canvas {
            let all = lastCanvas != canvas
            lastCanvas = canvas
            if all || b.minY != old.minY {
                shade[0].frame = CGRect(x: 0, y: 0, width: canvas.width, height: b.minY)
            }
            if all || b.maxY != old.maxY {
                shade[1].frame = CGRect(x: 0, y: b.maxY, width: canvas.width, height: canvas.height - b.maxY)
            }
            let vertical = all || b.minY != old.minY || b.height != old.height
            if vertical || b.minX != old.minX {
                shade[2].frame = CGRect(x: 0, y: b.minY, width: b.minX, height: b.height)
            }
            if vertical || b.maxX != old.maxX {
                shade[3].frame = CGRect(x: b.maxX, y: b.minY, width: canvas.width - b.maxX, height: b.height)
            }
            stroke.frame = b.insetBy(dx: -1, dy: -1)
        }
        cursorArea = editor
        tracking(editor != nil)
        if let editor {
            let area = editor.toolbar
            let frame = CGRect(x:area.minX-editor.limits.minX,y:editor.limits.maxY-area.maxY,width:area.width,height:area.height)
            if bar == nil {
                let controls = CaptureBar(size: frame.size)
                addSubview(controls)
                bar = controls
            }
            bar?.frame = frame
            bar?.isHidden = false
        } else if bar?.isHidden == false { bar?.isHidden = true }
        if editing {
            window?.invalidateCursorRects(for:self)
            let xs = [b.minX,b.maxX,b.maxX,b.minX,b.midX,b.maxX,b.midX,b.minX]
            let ys = [b.maxY,b.maxY,b.minY,b.minY,b.maxY,b.midY,b.minY,b.midY]
            for (index, handle) in handles.enumerated() {
                handle.isHidden = index >= 4 && min(b.width, b.height) <= 24
                handle.position = CGPoint(x: xs[index], y: ys[index])
            }
        }
        let pixels = CGSize(width: (b.width * scale).rounded(), height: (b.height * scale).rounded())
        // 边框跟随屏幕刷新率，尺寸文字每秒最多刷新 15 次，松手时显示最终值。
        let now = CACurrentMediaTime()
        if pixels != lastSize && (editing || now >= nextLabel) {
            nextLabel = now + 1.0 / 15
            lastSize = pixels
            sizeText.string = "\(Int(pixels.width)) × \(Int(pixels.height))"
        }
        let width: CGFloat = 88
        var x = editing ? b.minX : pointer.x + 15
        var y = editing ? b.maxY + 10 : pointer.y - 34
        if editing && y > bounds.height - 26 {
            x = b.maxX + 12
            y = b.maxY - 28
            if x + width > bounds.width - 6 { x = b.minX - width - 12 }
        }
        tagLayer.frame = CGRect(x: max(6, min(x, bounds.width - width - 6)),
                                y: max(6, min(y, bounds.height - 28)), width: width, height: 22)
        CATransaction.commit()
    }
}

// 定格按钮或调整截图时借用焦点，译文浮窗仍不接管键盘。
private final class EditingPanel: QuietPanel {
    override var canBecomeKey: Bool { true }
}
final class SelectionOutline {
    private var outline: NSPanel?
    private var retire: DispatchWorkItem?
    private var geometry = CGRect.zero
    private var interval = 0.0
    private var nextFrame = 0.0
    private var latest: CGRect?
    private var scheduled: DispatchWorkItem?
    var pointer: CGPoint?

    // 首次展示不抢焦点，开始框选时继续使用同一图层。
    func freeze(_ image: CGImage, in bounds: CGRect) {
        if outline?.isVisible == true && geometry == bounds { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        paint(CGRect(origin: center, size: .zero), toolbar: nil, frozen: image)
    }

    // 存好原帧后再借用焦点，让带搜索框的浮层收起。普通文字仍允许左键穿透选字。
    func showReady(overControl: Bool) {
        guard let panel = outline else { return }
        if overControl {
            panel.ignoresMouseEvents = false
            panel.makeKeyAndOrderFront(nil)
        }
        (panel.contentView as? RegionView)?.showPrompt(ready:true)
    }

    func beginDrag() {
        guard let panel = outline else { return }
        (panel.contentView as? RegionView)?.hideHint()
        if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
        NSCursor.crosshair.set()
    }

    func arm(at point: CGPoint) {
        scheduled?.cancel()
        scheduled = nil
        latest = nil
        nextFrame = 0
        paint(CGRect(origin: point, size: .zero), toolbar: nil, prompt: true)
    }

    func show(_ rect: CGRect?, toolbar: CGRect? = nil) {
        if let rect, toolbar == nil {
            latest = rect
            guard scheduled == nil else { return }
            let delay = nextFrame - CACurrentMediaTime()
            if delay > 0 {
                let item = DispatchWorkItem { [weak self] in self?.flush() }
                scheduled = item
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            } else { flush() }
            return
        }
        scheduled?.cancel()
        scheduled = nil
        latest = nil
        nextFrame = 0
        if let rect {
            paint(rect, toolbar: toolbar)
        } else {
            pointer = nil
            guard let panel = outline else { return }
            (panel.contentView as? RegionView)?.suspend()
            guard panel.isVisible else { return }
            if !panel.ignoresMouseEvents { NSCursor.arrow.set() }
            panel.orderOut(nil)
            // 连续框选复用一次窗口和工具条。移除跟踪后没有鼠标回调，短暂闲置即归还画布。
            let release = DispatchWorkItem { [weak self] in
                self?.outline = nil
                self?.geometry = .zero
                self?.retire = nil
            }
            retire = release
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: release)
        }
    }

    private func flush() {
        scheduled = nil
        guard let latest else { return }
        nextFrame = CACurrentMediaTime() + interval
        paint(latest, toolbar: nil)
    }

    private func paint(_ rect: CGRect, toolbar: CGRect?, prompt: Bool = false, frozen: CGImage? = nil) {
        if let retire {
            retire.cancel()
            self.retire = nil
        }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if outline == nil || !geometry.contains(center) {
            guard let screen = ScreenSpace.display(at: center) else { return }
            outline?.orderOut(nil)
            let panel = EditingPanel()
            panel.hasShadow = false
            panel.collectionBehavior.remove(.canJoinAllSpaces)
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
            panel.setFrame(screen.frame, display: false)
            geometry = ScreenSpace.flip(screen.frame)
            let rate = screen.maximumFramesPerSecond
            interval = 1 / Double(rate > 0 ? min(rate, 60) : 60)
            panel.contentView = RegionView(frame: CGRect(origin: .zero, size: screen.frame.size),
                                           scale: screen.backingScaleFactor)
            outline = panel
        }
        guard let panel = outline, let view = panel.contentView as? RegionView else { return }
        if panel.acceptsMouseMovedEvents != (toolbar != nil) {
            panel.acceptsMouseMovedEvents = toolbar != nil
        }
        if let frozen {
            panel.ignoresMouseEvents = true
            view.freeze(frozen)
            panel.orderFrontRegardless()
            return
        }
        if panel.ignoresMouseEvents || !panel.isVisible {
            panel.ignoresMouseEvents = false
            NSCursor.crosshair.set()
        }
        if prompt {
            view.showPrompt()
            panel.orderFrontRegardless()
            return
        }
        // 缓存所在屏的坐标变换，高频拖动时不枚举显示器。
        let local = CGRect(x: rect.minX - geometry.minX, y: geometry.maxY - rect.maxY,
                           width: rect.width, height: rect.height)
        let mouse = pointer ?? CGPoint(x: rect.maxX, y: rect.maxY)
        var editor: RegionEditor?
        if toolbar != nil {
            editor = RegionEditor(start: rect.origin, limits: geometry)
            editor?.box = rect
        }
        view.display(box: local, pointer: CGPoint(x: mouse.x - geometry.minX, y: geometry.maxY - mouse.y),
                     editor: editor)
        if toolbar != nil && !panel.isKeyWindow {
            panel.makeKeyAndOrderFront(nil)
        } else if !panel.isVisible { panel.orderFrontRegardless() }
        if toolbar != nil { view.updatePointer(at:ScreenSpace.flip(NSEvent.mouseLocation)) }
    }
}
