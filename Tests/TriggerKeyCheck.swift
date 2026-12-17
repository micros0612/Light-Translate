import AppKit
import Carbon.HIToolbox

// 偏好仅存于内存，不触碰应用偏好或系统的 Fn 设置。
private final class Preferences: UserDefaults {
    var values: [String:Any] = [:]
    override func object(forKey key:String) -> Any? { values[key] }
    override func string(forKey key:String) -> String? { values[key] as? String }
    override func set(_ value:Any?,forKey key:String) { values[key] = value }
}

@main @MainActor
enum TriggerKeyCheck {
    static var count = 0
    static func expect(_ value:Bool, _ name:String) {
        guard value else { print("FAIL",name);exit(2) }
        count += 1
        print("PASS",name)
    }
    static func main() {
        let defaults = Preferences()
        expect(TriggerKey.current(in:defaults) == .fn && TriggerGesture().key == .fn,"new default Fn")
        defaults.set(true,forKey:"rightOption")
        expect(TriggerKey.current(in:defaults) == .rightOption,"old explicit right")
        defaults.set(false,forKey:"rightOption")
        expect(TriggerKey.current(in:defaults) == .leftOption,"old explicit left")
        expect(TriggerKey.fn.code == Int64(kVK_Function) && TriggerKey.fn.flag == .maskSecondaryFn,"Fn key and modifier")
        expect(TriggerKey.leftOption.code == Int64(kVK_Option) && TriggerKey.rightOption.code == Int64(kVK_RightOption),"Option key codes")
        expect(TriggerGesture.threshold == 200_000_000,"200 ms")
        let p = CGPoint(x:10,y:20), q = CGPoint(x:180,y:60)
        let bounds = CGRect(x:0,y:0,width:400,height:200)
        let rect = CGRect(x:10,y:20,width:170,height:40)
        for key in TriggerKey.allCases {
            let name = key.rawValue
            key.save(in:defaults)
            expect(TriggerKey.current(in:defaults) == key,name+" persistence")
            var g = TriggerGesture()
            g.key = key
            @discardableResult
            func event(_ t:CGEventType,_ flags:CGEventFlags,_ code:Int64=0,_ ms:UInt64=250,_ point:CGPoint?=nil) -> TriggerGesture.Action {
                g.handle(t,flags:flags,code:code,point:point ?? p,time:ms*1_000_000,screen:bounds)
            }
            func press() { event(.flagsChanged,key.flag,key.code,0) }
            press()
            expect(g.waitingForHold && event(.flagsChanged,[],key.code,199) == .pass && !g.tracking,name+" 199 ms pass")
            press()
            expect(event(.flagsChanged,[],key.code,200) == .readSelection(p),name+" 200 ms selection")
            expect(event(.flagsChanged,[],key.code,250) == .pass && !g.tracking,name+" no double selection")
            for other in TriggerKey.allCases where other != key {
                event(.flagsChanged,other.flag,other.code,0)
                expect(!g.tracking && event(.flagsChanged,[],other.code) == .pass,name+" ignore "+other.rawValue)
            }
            for flag:CGEventFlags in [.maskShift,.maskCommand,.maskControl,key == .fn ? .maskAlternate:.maskSecondaryFn] {
                event(.flagsChanged,key.flag.union(flag),key.code,0)
                expect(!g.tracking,name+" ignore combined modifier")
            }
            press()
            expect(event(.keyDown,key.flag,Int64(kVK_LeftArrow),80) == .pass && !g.tracking && event(.flagsChanged,[],key.code) == .pass,name+" keyboard shortcut")
            press()
            expect(event(.leftMouseDown,key.flag) == .startText && event(.leftMouseDragged,key.flag) == .plainText,name+" drag text")
            event(.flagsChanged,[],key.code)
            expect(event(.leftMouseUp,[],0,350,q) == .selection(q) && !g.tracking,name+" commit after key up")
            press()
            expect(event(.rightMouseDown,key.flag) == .begin && event(.rightMouseDragged,key.flag,0,280,q) == .draw(rect),name+" region")
            event(.rightMouseUp,key.flag,0,310,q)
            event(.flagsChanged,[],key.code)
            expect(event(.keyDown,[],36) == .finish(rect) && !g.tracking,name+" confirm")
            press()
            event(.rightMouseDown,key.flag)
            expect(event(.rightMouseUp,key.flag) == .arm(p),name+" trackpad")
            event(.flagsChanged,[],key.code)
            event(.leftMouseDown,[])
            event(.leftMouseUp,[],0,300,q)
            expect(event(.keyDown,[],53) == .cancel && !g.tracking,name+" cancel")
            // 键盘已经发过物理按下事件，后续鼠标事件不一定重复注明这个修饰键。
            expect(event(.rightMouseDown,[]) == .pass,name+" ordinary right click")
            press()
            expect(event(.rightMouseDown,[],0,199) == .pass && !g.tracking,name+" early right click")
            press()
            expect(event(.rightMouseDown,[],0,200) == .begin,name+" unflagged right button")
            event(.flagsChanged,[],key.code)
            expect(event(.rightMouseDragged,[],0,290,q) == .draw(rect),name+" unflagged drag")
            if case .edit(let r,_) = event(.rightMouseUp,[],0,330,q) {
                expect(r == rect,name+" unflagged up")
            } else { exit(2) }
            expect(event(.keyDown,[],36) == .finish(rect),name+" unflagged finish")
            press()
            expect(event(.rightMouseDown,[.maskCommand]) == .pass,name+" protect other shortcuts")
            press()
            _ = event(.flagsChanged,[],key.code)
            expect(event(.rightMouseDown,[]) == .pass,name+" no interception after release")
            press()
            expect(event(.keyDown,key.flag,36) == .pass,name+" Return before freeze")
            for code:Int64 in [36,76] {
                press()
                g.frozenReady=true
                expect(event(.keyDown,key.flag,code) == .pass && !g.tracking,name+" Return never arms a region")
                g.reset()
            }
            press()
            g.frozenReady=true
            expect(event(.leftMouseDown,key.flag) == .startText,name+" frozen preserves text selection")
            expect(event(.leftMouseDragged,key.flag,0,290,q) == .plainText,name+" left drag after freeze")
            expect(event(.leftMouseUp,key.flag,0,330,q) == .selection(q),name+" left up after freeze")
            g.reset()
            press()
            g.frozenReady=true
            expect(event(.rightMouseDown,[]) == .begin,name+" direct frozen right down")
            expect(event(.rightMouseDragged,[],0,320,q) == .draw(rect),name+" direct frozen drag")
            _ = event(.rightMouseUp,[],0,345,q)
            expect(event(.flagsChanged,[],key.code,360) == .pass,name+" no selection on key up after drag")
            expect(event(.keyDown,[],36,370) == .finish(rect),name+" only confirm after drawing")
            // 从浮层按钮按下右键后就松开触发键，保留这次拖动直到鼠标抬起。
            press()
            g.frozenReady=true
            expect(event(.rightMouseDown,key.flag,0,260) == .begin,name+" press on frozen control")
            expect(event(.flagsChanged,[],key.code,270) == .pass && g.tracking,name+" keep drag after trigger release")
            expect(event(.rightMouseDragged,[],0,285,q) == .draw(rect),name+" drag after trigger release")
            if case .edit(let r,_) = event(.rightMouseUp,[],0,310,q) {
                expect(r == rect,name+" toolbar after trigger release")
            } else { expect(false,name+" missing toolbar after trigger release") }
            expect(event(.keyDown,[],36,350) == .finish(rect) && !g.tracking,name+" confirm after trigger release")
            press()
            g.frozenReady=true
            expect(event(.keyDown,key.flag,53) == .cancel && !g.tracking,name+" cancel preview")
            g.allowRegion=false
            press()
            expect(event(.rightMouseDown,[]) == .pass,name+" disabled unflagged")
            press()
            expect(event(.rightMouseDown,key.flag) == .pass,name+" disabled flagged")
        }
        var g = TriggerGesture()
        _ = g.handle(.flagsChanged,flags:.maskSecondaryFn,code:Int64(kVK_RightArrow),point:p,time:0)
        expect(!g.tracking,"non-Fn key with secondaryFn flag")
        print("PASS TriggerKeyCheck",count)
    }
}
