import Foundation
import CoreGraphics

// 仅供退出测试使用。Reader 和管道按原样运行，只把 Vision 的调用换成有界阻塞。
enum VisionOCR {
    struct EmptyText: Error {}

    private static func stall(_ name: String) {
        let folder = Bundle.main.executableURL!.deletingLastPathComponent()
        try! String(getpid()).write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        sleep(5)
    }

    static func prepareRecognition() -> Bool {
        stall("warm")
        return true
    }

    static func recognize(_ image: CGImage, bounds: CGRect, pointer: CGPoint?) throws -> SourceText {
        stall("normal")
        return SourceText("ok")
    }
}
