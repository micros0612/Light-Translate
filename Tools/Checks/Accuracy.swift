import AppKit
import CoreGraphics
import CoreText
import Foundation

// 固定样本在内存中渲染，按生产协议发给同目录新编译的识别助手。
@main enum Accuracy {
    static func main() throws {
        let phrases = Examples.english + Examples.mixed
        let worker = Process()
        worker.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent(
            "LightOCR")
        let input = Pipe()
        let output = Pipe()
        worker.standardInput = input
        worker.standardOutput = output
        try worker.run()
        let stream = input.fileHandleForWriting
        defer {
            try? stream.close()
            if worker.isRunning { worker.terminate() }
        }
        var englishCorrect = 0
        for h in [160, 192, 240] {
            for (idx, phrase) in phrases.enumerated() {
                try autoreleasepool {
                    let width = 836
                    let c = CGContext(
                        data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.setFillColor(gray: 1, alpha: 1)
                    c.fill(CGRect(x: 0, y: 0, width: width, height: h))
                    let lines = phrase.components(separatedBy: "\n")
                    for (i, line) in lines.enumerated() {
                        let label = NSAttributedString(
                            string: line,
                            attributes: [.font: NSFont.systemFont(ofSize: (i == 1 && idx > 25) ? 19 : 46)])
                        c.textPosition = CGPoint(x: 44, y: (h / 2) - 18 + (lines.count - 1) * 30 - i * 60)
                        CTLineDraw(CTLineCreateWithAttributedString(label), c)
                    }
                    let image = c.makeImage()!
                    let frame = OCRFrame(
                        image, bounds: CGRect(x: 0, y: 0, width: 418, height: h / 2), pointer: nil)

                    try OCRPacket.send(frame.packet(colorSpace: image.colorSpace), to: stream)
                    try OCRPacket.send(image.dataProvider!.data! as Data, to: stream)
                    let response = try SourceText(
                        packet: OCRPacket.receive(from: output.fileHandleForReading))
                    let match = response.text == phrase
                    if idx < Examples.english.count && match { englishCorrect += 1 }
                    print("CASE", h, idx, match ? 1 : 0, response.confirmedEnglish ? 1 : 0)
                }
            }
        }
        try stream.close()
        worker.waitUntilExit()
        guard worker.terminationStatus == 0 && englishCorrect == 3 * Examples.english.count else { exit(6) }
    }
}
