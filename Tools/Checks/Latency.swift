import AppKit
import Translation

// 计时从确认选框开始。定格图为本程序绘制的 4K 画布，连续十二句不重复。
@main @MainActor enum Bench {
    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    static let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    static let area = CGRect(x: 400, y: 100, width: 418, height: 96)
    static let service = Translator()
    static func page(_ phrase: String) -> CGImage {
        let c = CGContext(
            data: nil, width: 3840, height: 2160, bitsPerComponent: 8, bytesPerRow: 3840 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let label = NSAttributedString(string: phrase, attributes: [.font: NSFont.systemFont(ofSize: 46)])
        c.textPosition = CGPoint(x: area.minX * 2 + 44, y: (screen.height - area.maxY) * 2 + 78)
        CTLineDraw(CTLineCreateWithAttributedString(label), c)
        return c.makeImage()!
    }
    static func check(_ phrase: String, _ i: Int) async throws {
        let frame = FrozenRegion(bounds: screen) { _ in page(phrase) }
        await withCheckedContinuation { cc in frame.whenReady { _ in cc.resume() } }
        let a = now()
        let task = frame.take(area)
        OCRService.shared.prime()
        _ = try await task.value
        let b = now()
        let read = try await TranslationInput.area(area, task).read()
        let c = now()
        guard read.text == phrase else {
            print("SOURCE_MISMATCH", i)
            exit(3)
        }
        let answer = try await service.translate(
            read.text, options: .init(provider: .apple, destination: .automatic, address: ""),
            confirmedEnglish: read.confirmedEnglish, fromRegion: true)
        let d = now()
        guard
            answer.target == .chinese
                && answer.text.unicodeScalars.contains(where: { (0x4e00...0x9fff).contains($0.value) })
        else { exit(4) }
        print("SAMPLE", i, b - a, c - b, d - c, d - a, read.confirmedEnglish)
    }
    static func run() async throws {
        let lines = Examples.english
        guard
            await LanguageAvailability().status(
                from: .init(identifier: "en"), to: .init(identifier: "zh-Hans")) == .installed
        else {
            print("Missing language packs")
            exit(5)
        }
        for i in 1...lines.count {
            try await check(lines[i - 1], i)
            try await Task.sleep(nanoseconds: 70_000_000)
        }
    }
    static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                print("ERROR", type(of: error), (error as? Notice)?.message ?? "")
                exit(2)
            }
        }
        app.run()
    }
}
