import CoreGraphics
import Foundation

// 用合成矩形模拟快速识别给出的文字框。测试额外笔画能否阻止采用残缺的英文结果。
@main enum MarginCheck {
    static func main() {
        let line = CGRect(x: 0.25, y: 0.60, width: 0.5, height: 0.2)
        func accept(_ extra: CGRect? = nil, dark: Bool = false, offset: Int = 0) -> Bool {
            let ctx = CGContext(data:nil, width:400, height:100, bitsPerComponent:8,
                                bytesPerRow:1600+offset, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(gray:dark ? 0 : 1, alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:400,height:100))
            ctx.setFillColor(gray:dark ? 1 : 0, alpha:1)
            ctx.fill(CGRect(x:100,y:60,width:200,height:20))
            if let extra { ctx.fill(extra) }
            return VisionOCR.plainMargins(in:ctx.makeImage()!, around:line)
        }
        precondition(accept())
        precondition(accept(dark:true))
        precondition(accept(CGRect(x:99,y:60,width:2,height:10)))
        precondition(!accept(CGRect(x:305,y:62,width:12,height:12)))
        precondition(!accept(CGRect(x:68,y:62,width:10,height:12),dark:true))
        precondition(!accept(CGRect(x:100,y:10,width:14,height:9)))
        precondition(!accept(CGRect(x:100,y:92,width:1,height:1)))
        precondition(!accept(offset:64))
        print("PASS MarginCheck 8")
    }
}
