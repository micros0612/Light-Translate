import Foundation
import CoreGraphics

@main
enum Reader {
    static func main() {
        if CommandLine.arguments.contains("--prepare") {
            exit(VisionOCR.prepareRecognition() ? 0 : 1)
        }
        // 每帧结束立即归还像素与 Vision 临时对象，闲时阻塞在输入管道。
        do {
            while true {
                try autoreleasepool {
                    let input = FileHandle.standardInput
                    let header = try OCRPacket.receive(from: input)
                    let (frame, space) = try OCRFrame.decode(header)
                    let pixels = try OCRPacket.receive(from: input)
                    guard let provider = CGDataProvider(data: pixels as CFData),
                          let image = CGImage(width: frame.width, height: frame.height,
                              bitsPerComponent: frame.componentBits, bitsPerPixel: frame.pixelBits,
                              bytesPerRow: frame.row, space: space ?? CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: frame.format), provider: provider,
                              decode: nil, shouldInterpolate: false, intent: .defaultIntent)
                    else { throw OCRPacket.Failure.invalidImage }
                    let text: SourceText
                    do {
                        text = try VisionOCR.recognize(image, bounds: frame.bounds, pointer: frame.pointer)
                    } catch is VisionOCR.EmptyText { text = SourceText("") }
                    try OCRPacket.send(text.packet, to: .standardOutput)
                }
            }
        } catch OCRPacket.Failure.disconnected { return }
        catch { exit(2) }
    }
}
