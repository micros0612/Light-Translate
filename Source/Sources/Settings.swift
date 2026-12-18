import SwiftUI
import Combine
import Translation
import ApplicationServices

private typealias LocalState<Value> = SwiftUI.State<Value>

enum SectionTab: CaseIterable {
    case access, services, appearance, manual
    var label: String {
        switch self {
        case .access: return L("General","通用")
        case .services: return L("Translation","翻译服务")
        case .appearance: return L("Appearance","外观")
        case .manual: return L("Translate Text","手动翻译")
        }
    }
    var icon: String {
        switch self {
        case .access: return "gearshape"
        case .services: return "character.bubble"
        case .appearance: return "paintbrush"
        case .manual: return "square.and.pencil"
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var tab = SectionTab.access
    @Published var options = TranslationOptions.current()
    @Published var accessible = false
    @Published var screen = false
    @Published var preparingOCR = false
    @Published var listening = false
    @Published var triggerKey = TriggerKey.current()
    @Published var region = UserDefaults.standard.object(forKey: "region") as? Bool ?? true
    @Published var paused = false
    @Published var chinese = LanguageUI.chinese
    @Published var solid = UserDefaults.standard.bool(forKey:"solidPanel")
    @Published var timing = UserDefaults.standard.bool(forKey:"showTiming")
    var refresh: () -> Void = {}
    var changed: () -> Void = {}
    var appearanceChanged: () -> Void = {}
    var translate: (String) -> Void = { _ in }
    // 与实际翻译会话使用同一种策略，通用页和下载页共用这次查询结果。
    @Published private(set) var languagesInstalled: Bool?
    private var languageCheck: Task<Void,Never>?
    private let languageAvailable: () async -> Bool

    init(languageAvailable: @escaping () async -> Bool = SettingsState.englishChineseAvailable) {
        self.languageAvailable = languageAvailable
    }

    private static func englishChineseAvailable() async -> Bool {
        let availability: LanguageAvailability
        if #available(macOS 26.4, *) {
            availability = LanguageAvailability(preferredStrategy: .lowLatency)
        } else {
            availability = LanguageAvailability()
        }
        return await availability.status(from: .init(identifier:"en"), to: .init(identifier:"zh-Hans")) == .installed
    }

    @MainActor func checkLanguages() {
        languageCheck?.cancel()
        let query = languageAvailable
        languageCheck = Task { @MainActor [weak self] in
            let installed = await query()
            guard !Task.isCancelled else { return }
            self?.languagesInstalled = installed
        }
    }
}

private let ink = Color(nsColor: NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? NSColor(white:0.79,alpha:1) : NSColor(white:0.23,alpha:1)
})
private struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var mode
    var body: some View {
        VStack(alignment:.leading,spacing:11) { content }
            .padding(.horizontal,17).padding(.vertical,14)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor).opacity(mode == .dark ? 0.84:0.80),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.primary.opacity(0.095)))
    }
}

// 高级选项与语言包下载保留系统 SwiftUI 接口，普通选区翻译和通用页不加载这些视图。
private struct DetailPage: View {
    @ObservedObject var state: SettingsState
    let tab: SectionTab
    @LocalState private var package: TranslationSession.Configuration?
    @LocalState private var preparingPair = false
    @LocalState private var note = ""
    private var installed: Bool { state.languagesInstalled == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch tab {
            case .access: languageRow
            case .services: ServicesView(state: state, language: languageRow)
            case .manual: ManualView(state: state)
            case .appearance: AppearanceView(state: state)
            }
            if tab != .access { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(ink)
        .task { if tab == .services { state.checkLanguages() } }
        .translationTask(package) { session in
            defer { preparingPair = false }
            do {
                try await session.prepareTranslation()
                note = L("When the download finishes, click Check Again in General.", "后台下载完成后，请在通用页点「重新检测」。")
            } catch {
                note = L("Download in Language & Region in System Settings.", "请在系统设置的「语言与地区」中下载。")
            }
            state.checkLanguages()
        }
    }

    private var languageRow: some View {
        SetupRow(icon: "character.book.closed.fill", color: ink, title: L("English & Chinese", "中英语言包"),
                 detail: installed ? L("Available for offline translation.", "英语与简体中文已就绪，可离线使用。") :
                    (preparingPair ? L("Confirm the download in the system dialog.", "请按系统提示确认下载。") : (note.isEmpty ? L("Download languages for on-device translation.", "用于 Apple 本机翻译，原文留在本机。") : note)),
                 done: installed, actionName: preparingPair ? L("Preparing…", "准备中…") : L("Download", "准备语言包"), action: {
            preparingPair = true
            note = ""
            if package == nil {
                package = .init(source: .init(identifier: "en"), target: .init(identifier: "zh-Hans"))
            } else {
                package?.invalidate()
            }
        }).disabled(preparingPair)
    }
}

private struct SetupRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String
    let done: Bool
    var actionName = L("Allow…", "去授权")
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17,weight: .medium))
                .foregroundStyle(color).frame(width: 36, height: 36)
                .background(color.opacity(0.105), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if done {
                Label(L("Ready", "已就绪"), systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(ink)
            } else {
                Button(actionName, action: action).buttonStyle(.bordered)
                    .accessibilityLabel(title + ", " + actionName)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(title)
    }
}

private struct AppearanceView:View {
    @ObservedObject var state:SettingsState
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Card {
                HStack {
                    Text(L("Window Material","窗口材质"))
                    Spacer()
                    Picker(L("Window Material","窗口材质"),selection:$state.solid) {
                        Text(L("Frosted","毛玻璃")).tag(false)
                        Text(L("Solid","纯色")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        .onChange(of:state.solid) {
                            UserDefaults.standard.set(state.solid,forKey:"solidPanel")
                            state.refresh()
                        }
                }
                Divider()
                Toggle(L("Show processing time","显示处理耗时"),isOn:$state.timing)
                    .toggleStyle(.switch).controlSize(.small)
                    .onChange(of:state.timing) {UserDefaults.standard.set(state.timing,forKey:"showTiming")}
            }
            Text(L("Solid reduces background blending. Both styles follow your Mac’s light and dark appearance.","纯色减少背景合成。两种材质均跟随系统的浅色或深色外观。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}

private struct ServicesView<Language: View>: View {
    let language: Language
    @ObservedObject var state: SettingsState
    @LocalState private var draft: TranslationOptions
    @LocalState private var appID = ""
    @LocalState private var secret = ""
    @LocalState private var message = ""
    @LocalState private var saved = false
    init(state: SettingsState, language: Language) {
        self.language = language
        self.state = state
        _draft = State(initialValue: state.options)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                row(L("Service", "翻译引擎")) {
                    Picker(L("Service", "翻译引擎"), selection: $draft.provider) {
                        ForEach(Provider.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().onChange(of: draft.provider) {
                        draft.address = TranslationOptions.savedAddress(draft.provider)
                        secret = ""
                        appID = ""
                        message = ""
                    }
                }
                row(L("Translate to", "目标语言")) {
                    Picker(L("Translate to", "目标语言"), selection: $draft.destination) {
                        ForEach(Destination.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden()
                }
                Divider()
                if draft.provider == .apple {
                    language
                } else {
                    row(L("Endpoint", "接口地址")) {
                        TextField(L("Full HTTPS endpoint", "完整 HTTPS 地址"), text: $draft.address)
                            .onChange(of: draft.address) { secret = ""; appID = ""; message = "" }
                        Button(L("Reset", "还原")) { draft.address = draft.provider.address }.disabled(draft.address == draft.provider.address)
                    }
                    if draft.provider == .baidu {
                        row("APP ID") { SecureField(L("Baidu Translation APP ID", "百度翻译开放平台 APP ID"), text: $appID) }
                    }
                    row(draft.provider == .baidu ? L("Secret key", "密钥") : "API Key") {
                        SecureField(L("Leave blank to use the saved credentials", "留空沿用此地址已保存的凭据"), text: $secret)
                    }
                    Text(draft.address == draft.provider.address ?
                         L("Credentials are saved in Keychain. This service receives the text you translate and may charge fees.", "凭据保存在 macOS 钥匙串。翻译时仅发送提取的文字，可能产生服务费用。") :
                         L("A custom endpoint receives your text and credentials. Use only a trusted endpoint and its own key.", "自定义接口会收到原文和鉴权信息。请确认地址可信，并填写该地址专用的凭据。"))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Link(L("Service guide ↗", "官方说明 ↗"), destination: URL(string: draft.provider.guide)!)
                Spacer()
                Text(message).font(.callout).foregroundStyle(saved ? Color.secondary : .red).lineLimit(2)
                Button(L("Save & Use", "保存并使用"), action: save).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 88, alignment: .leading).foregroundStyle(.secondary)
            content()
        }
    }

    private func save() {
        do {
            if draft.provider != .apple {
                _ = try draft.endpoint()
                let id = appID.trimmingCharacters(in: .whitespacesAndNewlines)
                let token = secret.trimmingCharacters(in: .whitespacesAndNewlines)
                if token.isEmpty && id.isEmpty {
                    guard UserDefaults.standard.string(forKey: "address." + draft.provider.rawValue) == draft.address else {
                        throw Notice(L("Enter credentials for this endpoint.", "请先填写该地址的凭据。"))
                    }
                } else {
                    guard !token.isEmpty, !token.contains(where: \.isNewline) else { throw Notice(L("Enter a single-line key.", "请填写单行密钥。")) }
                    if draft.provider == .baidu && id.isEmpty { throw Notice(L("Enter your Baidu APP ID.", "请同时填写百度 APP ID。")) }
                    try Credential(appID: id, secret: token).save(for: draft.account)
                }
            }
            draft.save()
            appID = ""
            secret = ""
            state.options = draft
            state.changed()
            saved = true
            message = L("Saved", "已保存")
        } catch {
            saved = false
            message = error.localizedDescription
        }
    }
}

private struct ManualView: View {
    @ObservedObject var state: SettingsState
    @LocalState private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                HStack {
                    Label(L("Source text", "原文"), systemImage: "text.alignleft").font(.body.weight(.medium))
                    Spacer()
                    Text(state.options.destination.title).foregroundStyle(.secondary)
                }
                Divider()
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(L("Type or paste a word, a sentence or a paragraph…", "输入或粘贴要翻译的单词、句子或段落…")).foregroundStyle(.tertiary).padding(.leading, 5)
                    }
                    TextEditor(text: $text).scrollContentBackground(.hidden).font(.system(size: 15))
                }.frame(height: 214)
            }
            HStack {
                Text(L("Use the saved service without global access.", "使用已保存的翻译服务，无需全局权限。")).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(L("Clear", "清空")) { text = "" }.disabled(text.isEmpty)
                Button(L("Translate  ⌘↩", "翻译  ⌘↩")) { state.translate(text) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

// 常用设置只使用原生控件，避免只检查一次权限就长期驻留完整的 SwiftUI 界面。
@MainActor final class SettingsBoard: NSView {
    override var isFlipped: Bool { true }
    private let state: SettingsState
    private var current: SectionTab?
    private var chinese: Bool?
    private let backdrop = NSView(frame:CGRect(x:0,y:0,width:764,height:578))
    private var cards: [CGRect] = []
    private var separators: [CGFloat] = []
    private var material: NSVisualEffectView?
    private var statusLabel: NSTextField!
    private var engineLabel: NSTextField!
    private var check: NSButton?
    private var accessRow: NSView?
    private var screenRow: NSView?
    private var languageUpdate: AnyCancellable?
    private var downloadRow: NSView?
    private var preparing = false

    init(state: SettingsState) {
        self.state = state
        super.init(frame: CGRect(x: 0, y: 0, width: 764, height: 578))
        sync()
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        styleBackground()
    }

    // 背景由静态图层合成，不为整个窗口维持一张双倍分辨率的绘图缓冲区。
    private func styleBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance { applyColors() }
    }

    private func applyColors() {
        guard let layer = backdrop.layer else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.sublayers = nil
        layer.backgroundColor = NSColor.windowBackgroundColor.cgColor
        let shade = CAGradientLayer()
        shade.frame = CGRect(x:195,y:0,width:569,height:578)
        shade.startPoint = CGPoint(x:0,y:1)
        shade.endPoint = CGPoint(x:0.8,y:0)
        let start = NSColor(white: dark ? 0.158 : 0.989,alpha:1)
        let end = dark ? NSColor(white:0.105,alpha:1) : NSColor(srgbRed:0.924,green:0.931,blue:0.944,alpha:1)
        shade.colors = [start.cgColor,end.cgColor]
        layer.addSublayer(shade)
        func tile(_ frame:CGRect,_ color:NSColor) -> CALayer {
            let tile = CALayer()
            tile.frame = CGRect(x:frame.minX,y:578-frame.maxY,width:frame.width,height:frame.height)
            tile.backgroundColor = color.cgColor
            layer.addSublayer(tile)
            return tile
        }
        _ = tile(CGRect(x:194.5,y:0,width:0.5,height:578),.separatorColor)
        for rect in cards {
            let card = tile(rect,NSColor.controlBackgroundColor.withAlphaComponent(dark ? 0.84 : 0.80))
            card.cornerRadius = 15
            card.borderColor = NSColor.labelColor.withAlphaComponent(0.095).cgColor
            card.borderWidth = 1
        }
        for y in separators { _ = tile(CGRect(x:238,y:y,width:483,height:0.5),.separatorColor) }
    }

    @discardableResult private func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,
                                         size:CGFloat = 13,weight:NSFont.Weight = .regular,
                                         muted:Bool = false, in parent:NSView? = nil) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize:size,weight:weight)
        field.textColor = muted ? .secondaryLabelColor : .labelColor
        field.frame = CGRect(x:x,y:y,width:width,height:ceil(size * 1.4)+1)
        (parent ?? self).addSubview(field)
        return field
    }

    private func showPage() {
        languageUpdate = nil
        downloadRow = nil
        subviews.forEach { $0.removeFromSuperview() }
        current = state.tab
        chinese = state.chinese
        check = nil
        backdrop.wantsLayer = true
        addSubview(backdrop)
        cards = []
        separators = []
        accessRow = nil
        screenRow = nil
        let side = NSVisualEffectView(frame:CGRect(x:0,y:0,width:194.5,height:578))
        side.material = .sidebar
        side.blendingMode = .behindWindow
        addSubview(side)
        material = side
        let logo = NSImageView(frame:CGRect(x:18,y:44,width:34,height:34))
        logo.image = NSApp.applicationIconImage
        addSubview(logo)
        label(LanguageUI.name,60,50,132,size:16,weight:.semibold)
        for (i,tab) in SectionTab.allCases.enumerated() {
            let button = NSButton(title:"  "+tab.label, target:self, action:#selector(changeSection))
            button.tag = i
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize:13.5,weight:state.tab == tab ? .semibold : .regular)
            button.image = NSImage(systemSymbolName:tab.icon,accessibilityDescription:nil)?
                .withSymbolConfiguration(.init(pointSize:15,weight:.medium))
            button.imagePosition = .imageLeading
            button.contentTintColor = .labelColor
            button.setAccessibilityLabel(tab.label)
            button.setAccessibilitySelected(state.tab == tab)
            let row = CGRect(x:13,y:102+CGFloat(i)*43,width:169,height:37)
            if state.tab == tab {
                let selection = NSView(frame: row)
                selection.wantsLayer = true
                selection.layer?.cornerRadius = 10
                selection.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.14).cgColor
                addSubview(selection)
            }
            button.frame = row.insetBy(dx:10,dy:0)
            addSubview(button)
        }
        statusLabel = label("",21,478,167,weight:.semibold)
        statusLabel.setAccessibilityIdentifier("lt.status")
        engineLabel = label("",21,503,167,size:12,muted:true)
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.10.3"
        let number = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String
        label(version + (number.map { " (\($0))" } ?? ""), 21,526,166,size:11,muted:true)
        label(state.tab.label,221,34,350,size:24,weight:.semibold)
        if state.tab == .access {
            general()
        } else {
            let page = NSHostingView(rootView:DetailPage(state:state,tab:state.tab))
            page.frame = CGRect(x:221,y:85,width:517,height:476)
            addSubview(page)
        }
        styleBackground()
    }

    func sync() {
        let rebuilt = current != state.tab || chinese != state.chinese
        if rebuilt { showPage() }
        material?.state = state.solid || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? .inactive : .active
        material?.isHidden = state.solid || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        statusLabel.stringValue = state.paused ? L("Paused","已暂停") : state.listening ? L("Listening","监听已启用") :
            state.accessible ? L("Check access","需要重新检测") : L("Access needed","等待授权")
        engineLabel.stringValue = state.options.provider.title
        guard state.tab == .access else { return }
        if let check {
            check.title = state.paused ? L("Resume","继续翻译") : L("Check Again","重新检测")
            check.sizeToFit()
            check.setFrameOrigin(CGPoint(x:738-check.frame.width,y:39))
        }
        if let accessRow { update(accessRow,done:state.accessible) }
        if let screenRow {
            update(screenRow,done:state.screen)
            if preparing != state.preparingOCR {
                preparing = state.preparingOCR
                (screenRow.viewWithTag(20) as? NSTextField)?.stringValue = screenDescription
            }
        }
    }

    @objc private func changeSection(_ sender:NSButton) {
        let tab = SectionTab.allCases[sender.tag]
        guard tab != state.tab else { return }
        state.tab = tab
        sync()
    }
    private var screenDescription: String {
        state.preparingOCR ? L("Preparing on-device text recognition…","正在准备本机识别，仍可翻译选区。") :
            L("Region mode freezes one display on hold. Local only.","开启框选后长按暂存一屏，图片仅留在本机。")
    }

    private func general() {
        let button = NSButton(title:"",target:self,action:#selector(checkAgain))
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName:"arrow.clockwise",accessibilityDescription:nil)
        button.imagePosition = .imageLeading
        addSubview(button)
        check = button
        cards = [CGRect(x:221,y:85,width:517,height:156),CGRect(x:221,y:373,width:517,height:state.options.provider == .apple ? 181 : 121)]
        separators = [137,189,433]
        let title = L("App Language","界面语言")
        label(title,238,102,230)
        let language = NSPopUpButton(frame:CGRect(x:604,y:96,width:120,height:30))
        language.addItems(withTitles:["English","简体中文"])
        language.selectItem(at:state.chinese ? 1:0)
        language.setAccessibilityLabel(title)
        language.target = self
        language.action = #selector(changeLanguage)
        addSubview(language)
        label(L("Trigger Key","触发按键"),238,154,225)
        let keys = NSSegmentedControl(labels:TriggerKey.allCases.map(\.title),
            trackingMode:.selectOne,target:self,action:#selector(changeTriggerKey))
        keys.selectedSegment = TriggerKey.allCases.firstIndex(of:state.triggerKey) ?? 0
        keys.setAccessibilityLabel(L("Trigger Key","触发按键"))
        keys.sizeToFit()
        keys.setFrameOrigin(CGPoint(x:724-keys.frame.width,y:163-keys.frame.height/2))
        addSubview(keys)
        let name = L("Translate Region","框选翻译")
        label(name,238,206,320)
        let region = NSSwitch()
        region.controlSize = .small
        region.sizeToFit()
        region.setFrameOrigin(CGPoint(x:721-region.frame.width,y:215-region.frame.height/2))
        region.state = state.region ? .on : .off
        region.setAccessibilityRole(.checkBox)
        region.setAccessibilityLabel(name)
        region.target = self
        region.action = #selector(changeRegion)
        addSubview(region)
        let ms = TriggerGesture.threshold / 1_000_000
        label(L("Hold for \(ms) ms to translate selected text, or hold and left-drag to select.","选中文字后长按触发键 \(ms) 毫秒即译，也可长按后左拖选字。"),223,255,515,size:12,muted:true)
        label(L("Trackpad: hold the key, tap with two fingers, then drag with one.","触控板长按触发键后双指轻点，松键后再单指拖动。"),223,277,515,size:12,muted:true)
        label(L("When frozen, right-drag an area. Return translates. Esc cancels.","已定格时直接右键拖框，框好后回车翻译，Esc 取消。"),223,299,515,size:12,muted:true)
        label(L("Permissions & Languages","权限与语言"),223,340,480,size:14,weight:.semibold)
        accessRow = row(373,"hand.raised",LanguageUI.permission,LanguageUI.permissionDetail,#selector(allowAccess))
        screenRow = row(433,"viewfinder",LanguageUI.screenPermission,screenDescription,#selector(allowCapture))
        if state.options.provider == .apple {
            separators.append(493)
            let languageRow = row(493,"character.book.closed.fill",L("English & Chinese","中英语言包"),L("Checking language availability…","正在检查中英语言包…"),nil)
            languageUpdate = state.$languagesInstalled.compactMap { $0 }.sink { [weak self, weak languageRow] installed in
                guard let self, let languageRow else { return }
                self.showLanguageStatus(installed, in: languageRow)
            }
            state.checkLanguages()
        }
    }

    private func row(_ y:CGFloat,_ icon:String,_ title:String,_ detail:String,_ action:Selector?) -> NSView {
        let row = NSView(frame:CGRect(x:238,y:y,width:483,height:60))
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityIdentifier(title)
        let image = NSImageView(frame:CGRect(x:0,y:12,width:36,height:36))
        image.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:17,weight:.medium))
        image.contentTintColor = .secondaryLabelColor
        image.wantsLayer = true
        image.layer?.cornerRadius = 11
        image.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.11).cgColor
        row.addSubview(image)
        label(title,48,30,333,weight:.semibold,in:row)
        label(detail,48,11,350,size:12,muted:true,in:row).tag = 20
        let done = label(L("Ready","已就绪"),419,21,64,size:12,weight:.medium,in:row)
        done.alignment = .right
        done.tag = 21
        done.isHidden = true
        if let action {
            let button = NSButton(title:L("Allow…","去授权"),target:self,action:action)
            button.bezelStyle = .rounded
            button.sizeToFit()
            button.setFrameOrigin(CGPoint(x:486-button.frame.width,y:(60-button.frame.height)/2))
            button.setAccessibilityLabel(title+", "+button.title)
            button.tag = 22
            row.addSubview(button)
        }
        addSubview(row)
        return row
    }

    private func update(_ row:NSView,done:Bool) {
        row.viewWithTag(21)?.isHidden = !done
        row.viewWithTag(22)?.isHidden = done
    }

    // 下载时只隐藏原生行，保留重新检测入口。缺包状态不变时保留进行中的下载交互。
    private func showLanguageStatus(_ installed: Bool, in row: NSView) {
        row.isHidden = !installed
        if installed {
            downloadRow?.removeFromSuperview()
            downloadRow = nil
            (row.viewWithTag(20) as? NSTextField)?.stringValue = L("Available for offline translation.","英语与简体中文已就绪，可离线使用。")
            update(row,done:true)
        } else if downloadRow == nil {
            let download = NSHostingView(rootView:DetailPage(state:state,tab:.access))
            download.frame = row.frame
            addSubview(download)
            downloadRow = download
        }
    }

    @objc private func checkAgain() {
        state.paused = false
        state.refresh()
        if state.options.provider == .apple { state.checkLanguages() }
    }
    @objc private func changeLanguage(_ sender:NSPopUpButton) {
        state.chinese = sender.indexOfSelectedItem == 1
        LanguageUI.chinese = state.chinese
        state.appearanceChanged()
    }
    @objc private func changeTriggerKey(_ sender:NSSegmentedControl) {
        state.triggerKey = TriggerKey.allCases[sender.selectedSegment]
        state.triggerKey.save()
        state.refresh()
    }
    @objc private func changeRegion(_ sender:NSSwitch) {
        state.region = sender.state == .on
        UserDefaults.standard.set(state.region,forKey:"region")
        state.refresh()
    }
    @objc private func allowAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        openPrivacy("Accessibility")
    }
    @objc private func allowCapture() {
        if !CGRequestScreenCaptureAccess() {openPrivacy("ScreenCapture")}
        state.refresh()
    }
    private func openPrivacy(_ pane:String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+pane) {
            NSWorkspace.shared.open(url)
        }
    }
}
