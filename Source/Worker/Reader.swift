import Foundation
import CoreGraphics
import Darwin

@main
enum Reader {
    static func main() {
        // 主程序提前退出时，预热和正在运行的 Vision 请求可能一直读不到管道 EOF。
        // 只订阅启动者退出事件，不轮询。注册期间若父进程已变化，也立即丢弃本次工作。
        let parent = getppid()
        guard parent > 1 else { return }
        let lifetime = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
        lifetime.setRegistrationHandler { if getppid() != parent { _exit(0) } }
        lifetime.setEventHandler { _exit(0) }
        lifetime.activate()
        defer { lifetime.cancel() }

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
