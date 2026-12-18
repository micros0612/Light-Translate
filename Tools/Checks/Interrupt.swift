import CoreGraphics
import Darwin
import Foundation

struct Notice: Error {
    let message: String
    init(_ s: String) { message = s }
}
func L(_ a: String, _ b: String) -> String { a }
@main enum Interrupt {
    static func image(_ w: Int, _ h: Int) -> CGImage {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .makeImage()!
    }
    static func mark(_ s: String) async {
        print("MARK", s)
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                guard readLine() == "go" else { exit(7) }
                cont.resume()
            }
        }
    }
    static func nap(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }
    static func main() async {
        setbuf(stdout, nil)
        alarm(100)
        let service = OCRService(limit: .milliseconds(300))
        let small = image(32, 16)
        let large = image(2048, 1024)
        func request(_ img: CGImage) async throws -> SourceText {
            try await service.recognize(
                img, bounds: CGRect(x: 0, y: 0, width: img.width, height: img.height), pointer: nil)
        }
        await mark("base")
        var done = 0
        var cancelled = 0
        var queued = 0
        var failed = 0
        for index in 1...96 {
            let task = Task { try await request(index % 2 == 0 ? small : large) }
            await nap(42)
            let tasks = (1...6).map { _ in Task { try await request(small) } }
            await nap(6)
            for k in tasks { k.cancel() }
            for k in tasks {
                do {
                    _ = try await k.value
                    exit(2)
                } catch is CancellationError { queued += 1 } catch { exit(3) }
            }
            if index % 6 != 0 { task.cancel() }
            do {
                _ = try await task.value
                exit(4)
            } catch is CancellationError { cancelled += 1 } catch let n as Notice
                where n.message.contains("timed out")
            { failed += 1 } catch { exit(9) }
            done += 1
            if index % 24 == 0 {
                await nap(600)
                await mark(String(index))
            }
        }
        await nap(6900)
        await mark("final")
        print("DONE", done, cancelled, failed, queued)
        if (done, cancelled, failed, queued) != (96, 80, 16, 576) { exit(1) }
    }
}
