import Foundation
import CoreGraphics

@main enum PacketCheck {
    static func main() throws {
        var n=0
        func verify(_ ok:Bool, _ title:String){
            guard ok else { print("FAIL",title);exit(2) }
            n+=1
        }
        for space in [CGColorSpace(name:CGColorSpace.sRGB)!,CGColorSpace(name:CGColorSpace.displayP3)!,CGColorSpaceCreateDeviceRGB()] {
            for size in [1,371,2150] {
                let ctx=CGContext(data:nil,width:size,height:31,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                let im=ctx.makeImage()!
                let bounds=CGRect(x:-535.375,y:74.2,width:Double(size)/2,height:15.5)
                for pointer in [nil,CGPoint.zero,CGPoint(x:-17.24,y:81.35)] as [CGPoint?] {
                    let meta=OCRFrame(im,bounds:bounds,pointer:pointer)
                    let data=meta.packet(colorSpace:im.colorSpace)
                    let (d,s)=try OCRFrame.decode(data)
                    verify(d.width==im.width && d.height==im.height && d.row==im.bytesPerRow,"size")
                    verify(d.pixelBits==im.bitsPerPixel && d.componentBits==im.bitsPerComponent && d.format==im.bitmapInfo.rawValue,"format")
                    verify(d.bounds==bounds && d.pointer==pointer,"coordinates")
                    let ref=(im.colorSpace?.name).flatMap { CGColorSpace(name:$0) }
                    verify(s?.name as String? == ref?.name as String?,"space")
                    verify(try OCRFrame.decode(meta.packet(colorSpace:nil)).1 == nil,"unnamed")
                }
            }
        }
        for v in ["", "a\u{0}b\nc","Test","a\u{301}👨🏽‍💻漢字\n\u{2028}","".padding(toLength:100000,withPad:"a🌻文",startingAt:0)] {
            for flag in [true,false] {
                let src=SourceText(v,confirmedEnglish:flag)
                let d=try SourceText(packet:src.packet)
                verify(d.text.utf8.elementsEqual(src.text.utf8) && d.confirmedEnglish==flag,"UTF-8")
            }
        }
        verify((try? OCRFrame.decode(Data([0])))==nil,"short")
        verify((try? SourceText(packet:Data()))==nil,"empty")
        verify((try? SourceText(packet:Data([2])))==nil,"invalid")
        print("PASS",n,"roundtrip and boundary checks, header bytes",MemoryLayout<OCRFrame>.size)
    }
}
