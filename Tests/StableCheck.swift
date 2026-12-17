import Foundation
import AppKit

@main @MainActor
enum Check {
    static var tests=0
    static func test(_ result:Bool,_ what:String) {
        if !result {print("FAIL",what);exit(2)}
        tests+=1;print("PASS",what)
    }
    static func main() throws {
        let p=CGPoint(x:100,y:130),q=CGPoint(x:440,y:190)
        let clip=CGRect(x:0,y:0,width:1200,height:720)
        let expected=CGRect(x:100,y:130,width:340,height:60)
        var g=TriggerGesture()
        g.key = .leftOption
        func act(_ type:CGEventType,_ alt:Bool,_ key:Int64=0,_ location:CGPoint?=nil,_ ms:Int=220,_ clicks:Int64=1)->TriggerGesture.Action {
            g.handle(type,flags:alt ? .maskAlternate:[],code:key,point:location ?? p,time:UInt64(1000+ms)*1000000,screen:clip,clicks:clicks)
        }
        func press() {_=act(.flagsChanged,true,58,p,0)}
        press();test(act(.flagsChanged,false,58,p,199) == .pass,"199 ms")
        press();test(act(.flagsChanged,false,58,p,200) == .readSelection(p),"200 ms")
        test(act(.flagsChanged,false,58) == .pass,"single delivery")
        press();_=act(.keyDown,true,14);test(act(.flagsChanged,false,58) == .pass,"alternate shortcut")
        press();test(act(.leftMouseDown,true) == .startText,"left selection")
        test(act(.leftMouseDragged,true,0,q) == .plainText,"drag")
        test(act(.leftMouseUp,true,0,q) == .selection(q),"commit at release")
        press();test(act(.rightMouseDown,true) == .begin,"mouse")
        test(act(.rightMouseDragged,true,0,q) == .draw(expected),"drag crop")
        if case .edit(let box,_)=act(.rightMouseUp,true,0,q) {test(box==expected,"adjust before capture")} else {exit(2)}
        test(act(.keyDown,false,53) == .cancel && !g.tracking,"escape")
        press();_=act(.rightMouseDown,true)
        test(act(.rightMouseUp,true) == .arm(p),"trackpad")
        _=act(.flagsChanged,false,58)
        test(act(.leftMouseDown,false) == .begin,"subsequent left drag")
        _=act(.leftMouseDragged,false,0,q)
        _=act(.leftMouseUp,false,0,q)
        test(act(.keyDown,false,36) == .finish(expected) && !g.tracking,"return")
        press();_=act(.rightMouseDown,true);_=act(.rightMouseUp,true,0,q)
        let middle=CGPoint(x:220,y:160)
        _=act(.leftMouseDown,false,0,middle,480,2)
        test(act(.leftMouseUp,false,0,middle) == .finish(expected),"double click")
        g.allowRegion=false;press()
        test(act(.rightMouseDown,true) == .pass,"region disabled")
        g.reset();g.key = .rightOption;_=act(.flagsChanged,true,61,p,0)
        test(act(.flagsChanged,false,61) == .readSelection(p),"right Option")
        for (i,h) in RegionEditor.Handle.allCases.prefix(8).enumerated() {
            var ed=RegionEditor(start:p,limits:clip);ed.drag(to:q)
            let f=ed.box
            let pt=CGPoint(x:h.left ? f.minX:(h.right ? f.maxX:f.midX),y:h.top ? f.minY:(h.bottom ? f.maxY:f.midY))
            test(ed.hit(pt)==h,"handle \(i)")
            ed.begin(at:pt);ed.drag(to:CGPoint(x:pt.x+9,y:pt.y+8))
            let new=ed.box
            test(new != f && (h.left ? new.maxX==f.maxX:new.minX==f.minX) && (h.top ? new.maxY==f.maxY:new.minY==f.minY),"resize \(i)")
        }
        var ed=RegionEditor(start:q,limits:clip);ed.drag(to:p)
        test(ed.box==expected,"reverse")
        ed.begin(at:middle);ed.drag(to:CGPoint(x:-700,y:-800))
        test(ed.box.origin == .zero && ed.box.size == expected.size,"move clip")
        let edge=ScreenSpace.placement(size:CGSize(width:354,height:185),anchor:CGRect(x:-34,y:45,width:26,height:24),visible:CGRect(x:-1300,y:-400,width:1300,height:960))
        test(edge.maxX <= -10 && edge.minY >= -390,"secondary geometry")
        test(WordBoundary.word(in:"😀 translate today",utf16Offset:4)=="translate","UTF16")
        test(WordBoundary.word(in:"An event-driven test",utf16Offset:10)=="event-driven","hyphen")
        test(WordBoundary.word(in:"don't stop",utf16Offset:3)=="don't","apostrophe")
        test(WordBoundary.word(in:"answer",utf16Offset:6)==nil,"end offset")
        test(Translator.language(of:"The river runs past the city.")=="en","English")
        test(Translator.language(of:"今天是一场中文测试。").hasPrefix("zh"),"Chinese")
        let long=String(repeating:"This is a sentence. 这是中文。\n👋🏼 abc  ",count:550)
        let pieces=TextPart.split(long)
        test(pieces.count>2 && pieces.allSatisfy{$0.input.utf8.count<=4500} && pieces.map{$0.input+$0.separator}.joined()==long,"lossless splitting")
        test(!WeChatSelection.enabled,"copy disabled")
        for addr in ["http://example.invalid/","https://example.invalid/?a=b","https://name@example.invalid/","https://example.invalid/#address"] {
            let opt=TranslationOptions(provider:.google,destination:.automatic,address:addr)
            test((try? opt.endpoint())==nil,"endpoint rejection")
        }
        for provider in [Provider.baidu,.google,.deepLFree,.deepLPro] {
            let options=TranslationOptions(provider:provider,destination:.chinese,address:provider.address)
            let request=try CloudAPI.request(for:"cat+dog&fish",target:.chinese,options:options,credential:Credential(appID:"demo",secret:"fixture"),salt:"42")
            test(request.httpMethod=="POST" && request.url?.scheme=="https" && request.url?.query==nil,"post \(provider)")
            let body=request.httpBody!
            let reply:String
            switch provider {
            case .baidu:
                let payload=String(decoding:body,as:UTF8.self)
                test(payload.contains("cat%2Bdog%26fish") && payload.contains("sign=17e82f702550880a652da102f333c76e"),"Baidu signature")
                reply=#"{"trans_result":[{"dst":"样本"}]}"#
            case .google:
                let json=try JSONSerialization.jsonObject(with:body) as! [String:Any]
                test(json["target"] as? String=="zh-CN" && request.value(forHTTPHeaderField:"X-Goog-Api-Key")=="fixture","Google fixture")
                reply=#"{"data":{"translations":[{"translatedText":"样本"}]}}"#
            default:
                let json=try JSONSerialization.jsonObject(with:body) as! [String:Any]
                test(json["target_lang"] as? String=="ZH-HANS" && request.value(forHTTPHeaderField:"Authorization")=="DeepL-Auth-Key fixture","DeepL fixture")
                reply=#"{"translations":[{"text":"样本"}]}"#
            }
            test(try CloudAPI.translation(Data(reply.utf8),status:200,provider:provider)=="样本","reply \(provider)")
            for code in [200,302,401,429,503] {
                test((try? CloudAPI.translation(Data(),status:code,provider:provider))==nil,"empty or rejected HTTP \(code)")
            }
        }
        print("TOTAL",tests)
    }
}
