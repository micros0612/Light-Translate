import AppKit
import ScreenCaptureKit

// 不下载或移除用户的语言，只替换系统查询结果。界面沿用应用的真实控件和刷新动作。
private actor Availability {
    private var requests: [Int:CheckedContinuation<Bool,Never>] = [:]
    private var count = 0
    func query() async -> Bool {
        count += 1
        return await withCheckedContinuation { requests[count] = $0 }
    }
    func reply(_ n: Int, _ value: Bool) async {
        for _ in 0..<1000 {
            if let request = requests.removeValue(forKey:n) {
                request.resume(returning:value)
                return
            }
            try? await Task.sleep(nanoseconds:1_000_000)
        }
        fatalError("missing availability request")
    }
}

@main @MainActor
enum FixCheck {
    static func verify(_ condition: Bool, _ name: String) {
        guard condition else { print("FAIL",name);exit(2) }
        print("PASS",name)
    }

    static func main() async throws {
        // 使用可控的选区提交顺序，覆盖先选字和鼠标抬起后才提交选区的浏览器。
        var count = 0
        let first = try await AccessibleText.edgeSelection {
            count += 1
            return .init(text: "Ready")
        }
        verify(first.text == "Ready" && count == 1, "Edge existing text without delay")
        count = 0
        let delayed = try await AccessibleText.edgeSelection {
            count += 1
            return .init(text: count == 3 ? "The window is open." : nil)
        }
        verify(count == 3 && delayed.text == "The window is open.", "Edge late selection")
        count = 0
        let empty = try await AccessibleText.edgeSelection {
            count += 1
            return .init()
        }
        verify(empty.text == nil && count <= 4, "Edge bounded empty selection")
        count = 0
        let button = try await AccessibleText.edgeSelection {
            count += 1
            return .init(overControl: true)
        }
        verify(button.overControl && count == 1, "Edge button ready for region")
        let task = Task {
            try await AccessibleText.edgeSelection {
                withUnsafeCurrentTask { $0?.cancel() }
                return .init(text: "Stale")
            }
        }
        do {
            _ = try await task.value
            verify(false, "Edge cancelled")
        } catch is CancellationError { verify(true, "Edge cancelled") }
        do {
            _ = try await AccessibleText.edgeSelection { throw Notice("Protected") }
            verify(false, "Edge protected")
        } catch is Notice { verify(true, "Edge protected") }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        for (name,screen,scale) in [
            ("primary",CGRect(x:0,y:0,width:1440,height:900),2.0),
            ("left",CGRect(x:-1920,y:100,width:1920,height:1080),1.0),
            ("above",CGRect(x:350,y:-1440,width:2560,height:1440),2.0)
        ] {
            let rect = CGRect(x:screen.minX+10,y:screen.minY+18,width:380,height:76)
            let config = try ScreenText.captureConfiguration(rect,displayBounds:screen,scale:scale)
            verify(config.sourceRect == CGRect(x:10,y:18,width:380,height:76),name+" display-relative origin")
            verify(config.width == Int(380*scale) && config.height == Int(76*scale) && !config.showsCursor,name+" native pixels")
            let edge = CGRect(x:screen.maxX-6,y:screen.maxY-6,width:6,height:6)
            verify((try? ScreenText.captureConfiguration(edge,displayBounds:screen,scale:scale)) != nil,name+" edge")
            for invalid in [CGRect.zero,edge.offsetBy(dx:1,dy:0)] {
                verify((try? ScreenText.captureConfiguration(invalid,displayBounds:screen,scale:scale)) == nil,name+" refuse empty or split region")
            }
        }
        if #available(macOS 27.3,*) {
            verify(["System & App Protection Override","系统与App保护覆盖"].contains(LanguageUI.permission),"27.3 control title")
        }
        verify(["Screen & System Audio Recording","录屏与系统录音"].contains(LanguageUI.screenPermission),"recording title")
        let state = try await exerciseSettings()
        // AppKit 的临时引用离开调用栈后，再验证订阅在界面释放时断开。故意让状态存活。
        for _ in 0..<100 where observedBoard != nil { try await Task.sleep(nanoseconds:10_000_000) }
        withExtendedLifetime(state) { verify(observedBoard == nil, "observer does not retain board") }
        print("PASS FixCheck")
    }

    static weak var observedBoard: SettingsBoard?
    static func exerciseSettings() async throws -> SettingsState {
        let probe = Availability()
        let state = SettingsState(languageAvailable: { await probe.query() })
        state.options = .init(provider:.apple,destination:.automatic,address:"")
        var board: SettingsBoard? = SettingsBoard(state:state)
        observedBoard = board
        let title = L("English & Chinese","中英语言包")
        let row = board!.subviews.first { $0.accessibilityIdentifier() == title }!
        func download() -> NSView? { board?.subviews.first { $0 !== row && $0.frame == row.frame && !$0.isHidden } }
        func expectReady(_ ready: Bool) async {
            for _ in 0..<500 {
                if state.languagesInstalled == ready && row.isHidden != ready { break }
                try? await Task.sleep(nanoseconds:1_000_000)
            }
            verify(state.languagesInstalled == ready && row.isHidden != ready && (download() == nil) == ready,
                   ready ? "native ready replaces download" : "missing shows download")
            if ready { verify(row.viewWithTag(21)?.isHidden == false,"ready indicator visible") }
        }
        func recheck() {
            let action = NSSelectorFromString("checkAgain")
            let button = board!.subviews.compactMap { $0 as? NSButton }.first { $0.action == action }!
            verify(button.target === board && board!.responds(to:action),"Check Again binding")
            _ = board!.perform(action)
        }
        await probe.reply(1,false)
        await expectReady(false)
        let originalDownload = download()
        recheck()
        await probe.reply(2,false)
        await expectReady(false)
        verify(download() === originalDownload, "do not reset download")
        recheck()
        await probe.reply(3,true)
        await expectReady(true)
        recheck()
        await probe.reply(4,false)
        await expectReady(false)
        recheck()
        recheck()
        await probe.reply(6,true)
        await expectReady(true)
        await probe.reply(5,false)
        try? await Task.sleep(nanoseconds:40_000_000)
        await expectReady(true)
        state.tab = .appearance
        board!.sync()
        verify(row.superview == nil,"no stale row on tab change")
        state.tab = .access
        board!.sync()
        await probe.reply(7,true)
        board = nil
        return state
    }
}
