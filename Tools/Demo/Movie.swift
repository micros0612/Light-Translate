import AVFoundation
import AppKit
import CoreVideo
import Foundation
import ImageIO

enum FilmError: Error { case writer, buffer, read }
func video(_ folder: String) throws {
    let width = 1680
    let height = 1024
    let fps: Int32 = 30
    let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: folder + "/demo.mp4"), fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    writer.metadata = []
    let options: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 3_500_000,
            AVVideoMaxKeyFrameIntervalKey: 30, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
    ]
    let track = AVAssetWriterInput(mediaType: .video, outputSettings: options)
    track.expectsMediaDataInRealTime = false
    let attr: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
    ]
    let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track, sourcePixelBufferAttributes: attr)
    guard writer.canAdd(track) else { throw FilmError.writer }
    writer.add(track)
    guard writer.startWriting() else { throw writer.error ?? FilmError.writer }
    writer.startSession(atSourceTime: .zero)
    guard let pool = ad.pixelBufferPool else { throw FilmError.buffer }
    let n = 18 * Int(fps)
    for i in 0..<n {
        try autoreleasepool {
            while !track.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? FilmError.writer }
                Thread.sleep(forTimeInterval: 0.005)
            }
            var raw: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &raw) == kCVReturnSuccess, let b = raw else {
                throw FilmError.buffer
            }
            CVPixelBufferLockBaseAddress(b, [])
            let format =
                CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let c = CGContext(
                data: CVPixelBufferGetBaseAddress(b), width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: rgb,
                bitmapInfo: format)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            c.scaleBy(x: CGFloat(width) / W, y: CGFloat(height) / H)
            frame(Double(i) / Double(fps))
            NSGraphicsContext.restoreGraphicsState()
            c.flush()
            CVPixelBufferUnlockBaseAddress(b, [])
            guard ad.append(b, withPresentationTime: CMTime(value: Int64(i), timescale: fps)) else {
                throw writer.error ?? FilmError.writer
            }
        }
    }
    writer.endSession(atSourceTime: CMTime(value: Int64(n), timescale: fps))
    track.markAsFinished()
    let sem = DispatchSemaphore(value: 0)
    writer.finishWriting { sem.signal() }
    sem.wait()
    guard writer.status == .completed else { throw writer.error ?? FilmError.writer }
}
@main enum Demo {
    static func main() throws {
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let folder = "cache/stills"
        for (t, name) in [
            (1.45, "frozen"), (3.10, "menu"), (4.9, "menu-result"), (8.3, "lookup"), (12.35, "selection"),
            (15.78, "region"), (17.55, "image-result"),
        ] {
            save(art(1680, 1024) { frame(t) }, folder + "/" + name + ".png")
        }
        save(art(1680, 1024) { overview() }, folder + "/overview.png")
        try video(folder)
    }
}
