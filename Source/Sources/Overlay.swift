import AppKit
import AVFoundation
import QuartzCore

enum ScreenSpace {
    // 附屏可能在主屏上方或左边，转换高度只取主屏，不能使用当前屏高度。
    static func flip(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }

    static func flip(_ rect: CGRect) -> CGRect {
        CGRect(origin: flip(CGPoint(x: rect.minX, y: rect.maxY)), size: rect.size)
    }

    static func display(at point: CGPoint) -> NSScreen? {
        let displays = NSScreen.screens
        let location = CGPoint(x: point.x, y: (displays.first?.frame.maxY ?? 0) - point.y)
        return displays.first { $0.frame.contains(location) } ?? NSScreen.main
    }

    static func placement(size: CGSize, anchor: CGRect, visible: CGRect) -> CGRect {
        let limit = visible.insetBy(dx: 10, dy: 10)
        let x = max(limit.minX, min(anchor.minX - 22, limit.maxX - size.width))
        let below = anchor.minY - 18 - size.height
        let above = anchor.maxY + 16
        var y = below
        if below < limit.minY { y = above }
        y = max(limit.minY, min(y, limit.maxY - size.height))
        return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(deferCreation: Bool = false) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: deferCreation)
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }
}

// 将窗口材质、阴影与可见内容裁剪到同一轮廓。拉伸中间两点，圆角无需随窗口尺寸重绘。
func roundMaterial(_ view: NSVisualEffectView, radius: CGFloat) {
    let side = 2 * radius + 2
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    view.maskImage = image
    view.wantsLayer = true
    view.layer?.cornerRadius = radius
    view.layer?.cornerCurve = .circular
    view.layer?.masksToBounds = true
}

private final class PageView: NSView {
    override var isFlipped: Bool { true }
}

private final class PanelButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// 直接让合成器绘制静态渐变。窗口变高时只缩放图层，不再分配逐像素的绘图表面。
private final class PanelTint: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private let tint = CAGradientLayer()
    let separator = CALayer()
    private var solid = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        tint.startPoint = CGPoint(x: 0.41, y: 1)
        tint.endPoint = CGPoint(x: 0.59, y: 0)
        separator.actions = ["bounds": NSNull(), "position": NSNull()]
        tint.addSublayer(separator)
        layer = tint
        wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        apply(solid: solid)
    }

    func apply(solid: Bool) {
        self.solid = solid
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let alpha: CGFloat = solid ? 1 : (dark ? 0.72 : 0.78)
        let top = dark ? NSColor(white: 0.20, alpha: alpha) : NSColor(white: 1, alpha: alpha)
        let base = dark ? NSColor(white: 0.12, alpha: alpha) : NSColor(srgbRed: 0.937, green: 0.944, blue: 0.958, alpha: alpha)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        separator.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.22 : 0.15).cgColor
        tint.backgroundColor = solid ? top.cgColor : nil
        tint.colors = solid ? nil : [top.cgColor, base.cgColor]
        CATransaction.commit()
    }
}

final class ResultPanel: NSObject {
    var close: () -> Void = {}
    var configure: () -> Void = {}
    var selectRegion: () -> Void = {}
    private var regionButton: NSButton?
    private let window = QuietPanel(deferCreation: true)
    private let surface = NSVisualEffectView()
    private let tint = PanelTint(frame: .zero)
    private let page = PageView()
    private let accent = NSColor.labelColor
    private var latency: NSTextField?
    private let providerIcon = NSImageView()
    private var shownEngine: Provider?
    private var scroll: NSScrollView?
    private let heading = NSTextField(labelWithString: "")
    private let original = NSTextField(wrappingLabelWithString: "")
    private let result = NSTextField(wrappingLabelWithString: "")
    private let provider = NSTextField(labelWithString: "")
    private let mark = NSImageView()
    private let speaker = PanelButton()
    private let copy = PanelButton()
    private let gear = PanelButton()
    private let cross = PanelButton()
    private lazy var voice = AVSpeechSynthesizer()
    private var speaking = false
    private var copyReset: DispatchWorkItem?
    private var rendered = ""
    private var lastSolid: Bool?
    var isVisible: Bool { window.isVisible }
    var frame: CGRect { window.frame }

    override init() {
        super.init()
        window.hasShadow = true
        surface.material = .popover
        surface.blendingMode = .behindWindow
        surface.state = .active
        roundMaterial(surface, radius: 17)
        tint.frame = surface.bounds
        tint.autoresizingMask = [.width, .height]
        surface.addSubview(tint)
        window.contentView = surface
        window.setAccessibilityIdentifier("qing.panel")
        original.setAccessibilityIdentifier("qing.original")
        result.setAccessibilityIdentifier("qing.result")
        provider.setAccessibilityIdentifier("qing.engine")
        providerIcon.contentTintColor = .secondaryLabelColor
        for view in [page, heading, mark, providerIcon, provider, speaker, gear, cross, copy] as [NSView] {
            surface.addSubview(view)
        }
        page.addSubview(original)
        page.addSubview(result)
        heading.font = .systemFont(ofSize: 12, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        provider.font = .systemFont(ofSize: 11.5, weight: .medium)
        provider.textColor = .secondaryLabelColor
        original.maximumNumberOfLines = 0
        result.maximumNumberOfLines = 0
        mark.image = NSImage(systemSymbolName: "character.bubble.fill", accessibilityDescription: nil)
        mark.contentTintColor = .secondaryLabelColor
        makeButton(cross, icon: "xmark", label: L("Close  Esc", "关闭  Esc"), action: #selector(dismiss))
        makeButton(gear, icon: "gearshape", label: L("Settings", "设置"), action: #selector(settings))
        makeButton(speaker, icon: "speaker.wave.2", label: L("Read aloud", "朗读原文"), action: #selector(read))
        makeButton(copy, icon: "doc.on.doc", label: L("Copy translation", "复制译文"), action: #selector(copyText))
        copy.contentTintColor = accent
    }

    private func makeButton(_ button: NSButton, icon: String, label: String, action: Selector) {
        button.bezelStyle = .shadowlessSquare
        button.isBordered = true
        button.showsBorderOnlyWhileMouseInside = true
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: icon, accessibilityDescription: label)
        button.toolTip = label
        button.target = self
        button.action = action
        button.contentTintColor = .secondaryLabelColor
    }

    @objc private func frameText() {
        selectRegion()
    }

    @objc private func dismiss() { close() }
    @objc private func settings() { close(); configure() }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rendered, forType: .string)
        copy.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: L("Copied", "已复制"))
        copyReset?.cancel()
        let restore = DispatchWorkItem { [weak self] in self?.resetCopy() }
        copyReset = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: restore)
    }

    private func resetCopy() {
        guard let reset = copyReset else { return }
        reset.cancel()
        copyReset = nil
        copy.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: L("Copy translation","复制译文"))
    }

    @objc private func read() {
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate); return }
        let utterance = AVSpeechUtterance(string: original.stringValue)
        utterance.voice = AVSpeechSynthesisVoice(language: Translator.language(of: original.stringValue))
        voice.speak(utterance)
        speaking = true
    }

    func hide() {
        resetCopy()
        if speaking { voice.stopSpeaking(at: .immediate); speaking = false }
        window.orderOut(nil)
        rendered = ""
        original.stringValue = ""
        result.stringValue = ""
    }

    func show(at anchor: CGRect, source: String, answer: TranslationResult?, error: String? = nil, engine: Provider, duration: Double? = nil, offerRegion: Bool = false) {
        guard let screen = ScreenSpace.display(at: CGPoint(x: anchor.midX, y: anchor.midY)) else { return }
        let visible = screen.visibleFrame
        let short = source.count < 36 && !source.contains("\n")
        let width = min(short ? CGFloat(354) : 438, visible.width - 20)
        let inset: CGFloat = 20
        let inner = width - 2 * inset
        let pending = answer == nil && error == nil
        rendered = answer?.text ?? ""
        resetCopy()
        copy.isHidden = answer == nil
        speaker.isHidden = source.isEmpty
        let solid = UserDefaults.standard.bool(forKey:"solidPanel") || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if lastSolid != solid {
            lastSolid = solid
            surface.blendingMode = solid ? .withinWindow : .behindWindow
            surface.state = solid ? .inactive : .active
            tint.apply(solid: solid)
        }
        heading.stringValue = answer.map { "→ " + $0.target.title } ?? (pending ? L("Working…","正在处理") : LanguageUI.name)
        window.title = answer != nil ? L("Light Translate · Result", "轻译 · 翻译结果") : (pending ? L("Light Translate · Working", "轻译 · 正在处理") : L("Light Translate · Notice", "轻译 · 提示"))
        if let duration, UserDefaults.standard.bool(forKey:"showTiming") {
            if latency == nil {
                let label = NSTextField(labelWithString: "")
                label.setAccessibilityIdentifier("qing.duration")
                label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                label.textColor = .secondaryLabelColor
                label.alignment = .right
                label.toolTip = L("Time from the trigger to the translation result", "从触发翻译到译文返回的时间")
                surface.addSubview(label)
                latency = label
            }
            latency?.stringValue = String(format: "%.0f ms", duration)
        } else {
            latency?.stringValue = ""
        }
        if shownEngine != engine {
            providerIcon.image = NSImage(systemSymbolName: engine == .apple ? "laptopcomputer" : "globe", accessibilityDescription: nil)
            provider.stringValue = engine.title
            shownEngine = engine
        }
        original.stringValue = source
        original.font = .systemFont(ofSize: short ? 24 : 14, weight: short ? .semibold : .regular)
        original.textColor = short ? .labelColor : .secondaryLabelColor
        result.stringValue = error ?? answer?.text ?? (source.isEmpty ? L("Recognizing text…", "正在识别文字…") : L("Translating…", "正在翻译…"))
        result.font = .systemFont(ofSize: pending || error != nil ? 14 : (short ? 19 : 16), weight: .regular)
        result.textColor = error != nil || pending ? .secondaryLabelColor : (short ? accent : .labelColor)

        // 短词先显示原文，长段落将译文放在前面。只在内容溢出时滚动。
        var y: CGFloat = 0
        for label in short ? [original, result] : [result, original] {
            label.isHidden = label.stringValue.isEmpty
            if label.isHidden { continue }
            if y > 0 { y += short ? 8 : 15 }
            let fitted = label.cell!.cellSize(forBounds: CGRect(x: 0, y: 0, width: inner, height: 10000000))
            let height = ceil(fitted.height) + 2
            label.frame = CGRect(x: 0, y: y, width: inner, height: height)
            y += height
        }
        let bodyHeight = min(y, min(354, visible.height - 128))
        let height = bodyHeight + 111
        let size = CGSize(width: width, height: height)
        let position = ScreenSpace.placement(size: size, anchor: ScreenSpace.flip(anchor), visible: visible)
        let fresh = !window.isVisible
        let resized = window.frame.size != position.size
        if window.frame != position { window.setFrame(position, display: false) }
        if resized { window.invalidateShadow() }
        let titleWidth = ceil(heading.intrinsicContentSize.width)
        mark.frame = CGRect(x: inset + 1, y: height - 33, width: 16, height: 16)
        heading.frame = CGRect(x: inset + 22, y: height - 34, width: titleWidth + 2, height: 17)
        cross.frame = CGRect(x: width - 41, y: height - 38, width: 28, height: 26)
        latency?.frame = CGRect(x: width - 147, y: height - 34, width: 98, height: 17)
        let viewport = CGRect(x: inset, y: 58, width: inner, height: bodyHeight)
        // 短文直接展示。第一次溢出才安装滚动容器，切换内容时重置滚动位置。
        if y > bodyHeight && scroll == nil {
            let container = NSScrollView(frame: viewport)
            container.drawsBackground = false
            container.hasVerticalScroller = true
            container.autohidesScrollers = true
            container.scrollerStyle = .overlay
            page.removeFromSuperview()
            container.documentView = page
            surface.addSubview(container)
            scroll = container
        }
        if let scroll {
            scroll.frame = viewport
            page.frame = CGRect(x: 0, y: 0, width: inner, height: y)
            page.scroll(.zero)
        } else {
            page.frame = viewport
        }
        tint.separator.frame = CGRect(x: inset, y: 41, width: inner, height: 1 / screen.backingScaleFactor)
        providerIcon.frame = CGRect(x: inset, y: 12, width: 17, height: 17)
        provider.frame = CGRect(x: inset + 21, y: 12, width: width - 156, height: 17)
        if offerRegion {
            if regionButton == nil {
                let button = NSButton(title: L("Translate Region…","框选翻译…"), target: self, action: #selector(frameText))
                button.bezelStyle = .rounded
                button.controlSize = .small
                button.setAccessibilityIdentifier("qing.region")
                button.sizeToFit()
                surface.addSubview(button)
                regionButton = button
            }
            if let button = regionButton {
                let x = width - 48 - button.frame.width
                button.setFrameOrigin(NSPoint(x: x, y: ((42 - button.frame.height) * 0.5).rounded()))
                provider.frame.size.width = x - provider.frame.minX - 8
            }
        }
        regionButton?.isHidden = !offerRegion
        gear.frame = CGRect(x: width - 40, y: 8, width: 28, height: 26)
        copy.frame = CGRect(x: width - 73, y: 8, width: 28, height: 26)
        speaker.frame = CGRect(x: width - (copy.isHidden ? 73 : 106), y: 8, width: 28, height: 26)
        // 直接提交第一帧，避免为每次浮窗安排逐帧的窗口透明度更新。
        if fresh { window.orderFrontRegardless() }
    }
}
